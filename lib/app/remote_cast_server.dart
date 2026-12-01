/// The TV side of remote playback: a small HTTP server
/// the TV edition runs while the app is alive, accepting
/// the cast commands of core/remote_cast.dart from a
/// paired phone on the same LAN.
///
/// The server is deliberately dumb about playback: it
/// authenticates, parses, and hands a validated command
/// to the [RemoteCastCommandHandler] the UI layer wired
/// in, then maps the handler's answer back to HTTP. All
/// secret material (the PIN, the token) stays behind the
/// injected callbacks — the server compares and issues,
/// never logs a value (AGENTS.md §5's rule for credential
/// material applies to these too: logs name stages and
/// outcome codes only).
///
/// The server exists only while the process does: when
/// the TV app is not running (or Fire OS has reaped it)
/// nothing listens, and the phone's send simply fails to
/// connect — a stated v1 limit, not an error path here.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/core.dart';

/// Handles one authenticated, well-formed command.
/// Returns null when the command was accepted, or the
/// failure kind the phone should be told about.
typedef RemoteCastCommandHandler =
    Future<RemoteCastError?> Function(RemoteCastCommand command);

/// Largest command body accepted, in bytes. A command is
/// a few hundred bytes of JSON; the cap exists so a
/// malformed or hostile sender cannot make the TV buffer
/// an unbounded body.
const int remoteCastMaxBodyBytes = 16384;

class RemoteCastServer {
  RemoteCastServer({
    required this.currentPin,
    required this.currentToken,
    required this.issueToken,
    required this.onCommand,
    RemoteCastPairGuard? pairGuard,
    this.log,
  }) : pairGuard = pairGuard ?? RemoteCastPairGuard();

  /// The PIN currently shown for pairing, or null when
  /// none exists (pairing then always fails closed).
  final Future<String?> Function() currentPin;

  /// The token a past pairing issued, or null when no
  /// phone is paired (every command then fails closed).
  final Future<String?> Function() currentToken;

  /// Issues and persists a fresh token after a successful
  /// PIN check, returning it for the pair answer.
  final Future<String> Function() issueToken;

  final RemoteCastCommandHandler onCommand;
  final RemoteCastPairGuard pairGuard;

  /// Diagnostics sink (stages and outcome codes only —
  /// never a PIN or token value).
  final void Function(String message)? log;

  HttpServer? _server;

  bool get isListening => _server != null;

  /// The port actually bound (differs from the requested
  /// one only when a test asked for an ephemeral port).
  int get port => _server?.port ?? remoteCastPort;

  Future<void> start({int port = remoteCastPort}) async {
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server = server;
    server.listen(
      _handle,
      onError: (Object e) => log?.call('remote cast: listen error ($e)'),
    );
    log?.call('remote cast: listening on port ${server.port}');
  }

  Future<void> close() async {
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      final path = request.uri.path;
      if (request.method == 'POST' && path == remoteCastPairPath) {
        await _handlePair(request);
      } else if (request.method == 'POST' && path == remoteCastCommandPath) {
        await _handleCommand(request);
      } else if (request.method == 'GET' && path == remoteCastStatusPath) {
        await _handleStatus(request);
      } else {
        await _answer(request, 404, RemoteCastError.notFound);
      }
    } catch (e) {
      log?.call('remote cast: request handling failed ($e)');
      try {
        await _answer(request, 500, RemoteCastError.serverError);
      } catch (_) {
        // The connection is already gone; nothing to save.
      }
    }
  }

  Future<void> _handlePair(HttpRequest request) async {
    final now = DateTime.now();
    if (pairGuard.isLocked(now)) {
      await _answer(request, 429, RemoteCastError.pairLocked);
      return;
    }
    final body = await _readBody(request);
    if (body == null) {
      await _answer(request, 400, RemoteCastError.badRequest);
      return;
    }
    Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      json = null;
    }
    final pin = json is Map ? json['pin'] : null;
    final expected = await currentPin();
    // One answer for every failure shape — malformed,
    // unformatted, or simply wrong: the response must not
    // tell a guesser which part failed.
    if (pin is! String ||
        expected == null ||
        !isRemoteCastPinFormat(pin) ||
        !remoteCastSecretEquals(pin, expected)) {
      pairGuard.recordFailure(now);
      log?.call('remote cast: pair rejected');
      await _answer(request, 401, RemoteCastError.pinMismatch);
      return;
    }
    pairGuard.recordSuccess();
    final token = await issueToken();
    log?.call('remote cast: paired');
    final response = request.response;
    response.statusCode = 200;
    response.headers.contentType = ContentType.json;
    response.write(encodeRemoteCastPairAnswer(token));
    await response.close();
  }

  Future<void> _handleCommand(HttpRequest request) async {
    if (!await _authorized(request)) {
      await _answer(request, 401, RemoteCastError.unauthorized);
      return;
    }
    final body = await _readBody(request);
    final command = body == null ? null : RemoteCastCommand.tryDecode(body);
    if (command == null) {
      await _answer(request, 400, RemoteCastError.badRequest);
      return;
    }
    log?.call('remote cast: command ${command.type.name}');
    final error = await onCommand(command);
    if (error == null) {
      await _answerOk(request);
    } else {
      await _answer(request, _statusFor(error), error);
    }
  }

  Future<void> _handleStatus(HttpRequest request) async {
    if (!await _authorized(request)) {
      await _answer(request, 401, RemoteCastError.unauthorized);
      return;
    }
    final response = request.response;
    response.statusCode = 200;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode({'ok': true, 'paired': true}));
    await response.close();
  }

  Future<bool> _authorized(HttpRequest request) async {
    final presented = request.headers.value(remoteCastTokenHeader);
    final expected = await currentToken();
    if (presented == null || expected == null) return false;
    return remoteCastSecretEquals(presented, expected);
  }

  int _statusFor(RemoteCastError error) => switch (error) {
    RemoteCastError.unitNotFound ||
    RemoteCastError.titleNotFound ||
    RemoteCastError.channelNotFound ||
    RemoteCastError.notFound => 404,
    RemoteCastError.badRequest => 400,
    RemoteCastError.unauthorized => 401,
    RemoteCastError.pairLocked => 429,
    _ => 500,
  };

  /// Reads a request body up to the cap; null when the
  /// body overruns it (the caller answers bad request).
  Future<String?> _readBody(HttpRequest request) async {
    final builder = BytesBuilder();
    await for (final chunk in request) {
      builder.add(chunk);
      if (builder.length > remoteCastMaxBodyBytes) return null;
    }
    return utf8.decode(builder.takeBytes(), allowMalformed: true);
  }

  Future<void> _answerOk(HttpRequest request) async {
    final response = request.response;
    response.statusCode = 200;
    response.headers.contentType = ContentType.json;
    response.write(encodeRemoteCastAnswer(ok: true));
    await response.close();
  }

  Future<void> _answer(
    HttpRequest request,
    int status,
    RemoteCastError error,
  ) async {
    final response = request.response;
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(encodeRemoteCastAnswer(ok: false, error: error));
    await response.close();
  }
}
