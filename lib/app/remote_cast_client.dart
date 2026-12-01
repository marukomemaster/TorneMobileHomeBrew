/// The phone side of remote playback: pairs with a TV
/// and sends it cast commands (core/remote_cast.dart).
///
/// Every call reports one of three shapes, because the
/// phone's UI must never fail silently (the owner's one
/// hard requirement for the sender): the TV accepted, the
/// TV answered with a failure kind, or the TV could not
/// be reached at all — it is off, the app is not running
/// there, or the address is wrong.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/core.dart';

/// The outcome of a pair attempt. [token] is non-null
/// exactly on success; otherwise [error] names the TV's
/// refusal, or [unreachable] says no answer came back.
class RemoteCastPairOutcome {
  const RemoteCastPairOutcome._({
    this.token,
    this.error,
    this.unreachable = false,
  });

  factory RemoteCastPairOutcome.success(String token) =>
      RemoteCastPairOutcome._(token: token);

  factory RemoteCastPairOutcome.failure(RemoteCastError error) =>
      RemoteCastPairOutcome._(error: error);

  factory RemoteCastPairOutcome.unreachable() =>
      const RemoteCastPairOutcome._(unreachable: true);

  final String? token;
  final RemoteCastError? error;
  final bool unreachable;

  bool get ok => token != null;
}

/// The outcome of a command send. [error] is null exactly
/// on success (and the TV was reached).
class RemoteCastSendOutcome {
  const RemoteCastSendOutcome._({this.error, this.unreachable = false});

  factory RemoteCastSendOutcome.success() => const RemoteCastSendOutcome._();

  factory RemoteCastSendOutcome.failure(RemoteCastError error) =>
      RemoteCastSendOutcome._(error: error);

  factory RemoteCastSendOutcome.unreachable() =>
      const RemoteCastSendOutcome._(unreachable: true);

  final RemoteCastError? error;
  final bool unreachable;

  bool get ok => !unreachable && error == null;
}

class RemoteCastClient {
  RemoteCastClient({
    this.port = remoteCastPort,
    this.timeout = const Duration(seconds: 10),
    HttpClient Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? HttpClient.new;

  /// The TV's listening port. Production always uses
  /// [remoteCastPort]; the parameter exists so tests can
  /// aim at an ephemeral loopback port.
  final int port;

  final Duration timeout;
  final HttpClient Function() _clientFactory;

  /// Exchanges the [pin] shown on the TV for a pairing
  /// token at [tvHost].
  Future<RemoteCastPairOutcome> pair({
    required String tvHost,
    required String pin,
  }) async {
    final raw = await _request(
      tvHost,
      'POST',
      remoteCastPairPath,
      body: jsonEncode({'pin': pin}),
    );
    if (raw == null) return RemoteCastPairOutcome.unreachable();
    final answer = decodeRemoteCastAnswer(raw.statusCode, raw.body);
    if (!answer.ok) {
      return RemoteCastPairOutcome.failure(
        answer.error ?? RemoteCastError.unknown,
      );
    }
    final token = remoteCastTokenFromPairBody(raw.body);
    if (token == null) {
      return RemoteCastPairOutcome.failure(RemoteCastError.unknown);
    }
    return RemoteCastPairOutcome.success(token);
  }

  /// Sends one [command] to the paired TV at [tvHost].
  Future<RemoteCastSendOutcome> send({
    required String tvHost,
    required String token,
    required RemoteCastCommand command,
  }) async {
    final raw = await _request(
      tvHost,
      'POST',
      remoteCastCommandPath,
      token: token,
      body: command.encode(),
    );
    if (raw == null) return RemoteCastSendOutcome.unreachable();
    final answer = decodeRemoteCastAnswer(raw.statusCode, raw.body);
    if (answer.ok) return RemoteCastSendOutcome.success();
    return RemoteCastSendOutcome.failure(
      answer.error ?? RemoteCastError.unknown,
    );
  }

  /// Whether the TV at [tvHost] answers and accepts
  /// [token]: true when it does, false when it answered
  /// but refused, null when it could not be reached.
  Future<bool?> checkPaired({
    required String tvHost,
    required String token,
  }) async {
    final raw = await _request(
      tvHost,
      'GET',
      remoteCastStatusPath,
      token: token,
    );
    if (raw == null) return null;
    return decodeRemoteCastAnswer(raw.statusCode, raw.body).ok;
  }

  /// One HTTP round trip; null when no answer came back
  /// (refused, timed out, unresolvable host). The client
  /// is closed after every call: these are one-shot
  /// commands, not a session, and a pooled connection to
  /// a TV that may sleep is worth nothing.
  Future<({int statusCode, String body})?> _request(
    String tvHost,
    String method,
    String path, {
    String? token,
    String? body,
  }) async {
    final client = _clientFactory();
    try {
      final uri = Uri(scheme: 'http', host: tvHost, port: port, path: path);
      final request = await client.openUrl(method, uri).timeout(timeout);
      if (token != null) request.headers.set(remoteCastTokenHeader, token);
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(body);
      }
      final response = await request.close().timeout(timeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      return (statusCode: response.statusCode, body: text);
    } catch (_) {
      // SocketException (refused / unreachable host),
      // TimeoutException, HttpException, and a malformed
      // host's ArgumentError all read the same to the
      // viewer: the TV did not answer.
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
