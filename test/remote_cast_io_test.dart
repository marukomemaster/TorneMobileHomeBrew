/// Loopback tests for the remote playback HTTP halves:
/// the real server and the real client, talking over a
/// local ephemeral port. These cover the wire behaviour
/// the pure protocol tests cannot — authentication on
/// the endpoints, the pair exchange, the lockout over
/// HTTP, and the unreachable-TV outcome. Playback itself
/// is behind the server's command callback, which these
/// tests replace with a recorder.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/app/remote_cast_client.dart';
import 'package:tmhb/app/remote_cast_server.dart';
import 'package:tmhb/core/core.dart';

void main() {
  group('remote cast over loopback', () {
    late RemoteCastServer server;
    late RemoteCastClient client;
    late List<RemoteCastCommand> received;
    String? storedToken;
    RemoteCastError? handlerError;

    setUp(() async {
      received = [];
      storedToken = null;
      handlerError = null;
      server = RemoteCastServer(
        currentPin: () async => '123456',
        currentToken: () async => storedToken,
        issueToken: () async => storedToken = 'issued-token-0123456789',
        onCommand: (command) async {
          received.add(command);
          return handlerError;
        },
      );
      await server.start(port: 0);
      client = RemoteCastClient(port: server.port);
    });

    tearDown(() => server.close());

    test('pair with a wrong PIN is refused and issues nothing', () async {
      final outcome = await client.pair(tvHost: '127.0.0.1', pin: '999999');
      expect(outcome.ok, isFalse);
      expect(outcome.error, RemoteCastError.pinMismatch);
      expect(storedToken, isNull);
    });

    test('pair, then a command with the issued token lands', () async {
      final pair = await client.pair(tvHost: '127.0.0.1', pin: '123456');
      expect(pair.ok, isTrue);
      expect(pair.token, 'issued-token-0123456789');

      expect(
        await client.checkPaired(tvHost: '127.0.0.1', token: pair.token!),
        isTrue,
      );

      const command = RemoteCastCommand.playTitle(
        unitHost: '192.168.1.10',
        titleId: '42',
      );
      final sent = await client.send(
        tvHost: '127.0.0.1',
        token: pair.token!,
        command: command,
      );
      expect(sent.ok, isTrue);
      expect(received, [command]);
    });

    test('a command with a wrong token is unauthorized', () async {
      await client.pair(tvHost: '127.0.0.1', pin: '123456');
      final sent = await client.send(
        tvHost: '127.0.0.1',
        token: 'not-the-token',
        command: const RemoteCastCommand.stop(),
      );
      expect(sent.ok, isFalse);
      expect(sent.error, RemoteCastError.unauthorized);
      expect(received, isEmpty);
      expect(
        await client.checkPaired(tvHost: '127.0.0.1', token: 'not-the-token'),
        isFalse,
      );
    });

    test('a command before any pairing is unauthorized', () async {
      final sent = await client.send(
        tvHost: '127.0.0.1',
        token: 'anything',
        command: const RemoteCastCommand.stop(),
      );
      expect(sent.error, RemoteCastError.unauthorized);
      expect(received, isEmpty);
    });

    test('a handler refusal reaches the phone with its kind', () async {
      final pair = await client.pair(tvHost: '127.0.0.1', pin: '123456');
      handlerError = RemoteCastError.titleNotFound;
      final sent = await client.send(
        tvHost: '127.0.0.1',
        token: pair.token!,
        command: const RemoteCastCommand.playTitle(
          unitHost: '192.168.1.10',
          titleId: 'nope',
        ),
      );
      expect(sent.ok, isFalse);
      expect(sent.error, RemoteCastError.titleNotFound);
    });

    test('a malformed command body is a bad request', () async {
      final pair = await client.pair(tvHost: '127.0.0.1', pin: '123456');
      final raw = await _rawPost(
        server.port,
        remoteCastCommandPath,
        '{"v":1,"type":"play_title"}',
        token: pair.token,
      );
      expect(raw.statusCode, 400);
      expect(
        decodeRemoteCastAnswer(raw.statusCode, raw.body).error,
        RemoteCastError.badRequest,
      );
      expect(received, isEmpty);
    });

    test('an unknown path is a 404', () async {
      final raw = await _rawPost(server.port, '/nope', '{}');
      expect(raw.statusCode, 404);
    });

    test('repeated wrong PINs lock pairing, even for the right PIN', () async {
      for (var i = 0; i < 5; i++) {
        final outcome = await client.pair(tvHost: '127.0.0.1', pin: '000000');
        expect(outcome.error, RemoteCastError.pinMismatch);
      }
      final locked = await client.pair(tvHost: '127.0.0.1', pin: '123456');
      expect(locked.ok, isFalse);
      expect(locked.error, RemoteCastError.pairLocked);
      expect(storedToken, isNull);
    });

    test('a TV that is not there reads as unreachable', () async {
      // Bind then release a port so nothing listens on it.
      final probe = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = probe.port;
      await probe.close();
      final dead = RemoteCastClient(port: deadPort);
      final sent = await dead.send(
        tvHost: '127.0.0.1',
        token: 'x',
        command: const RemoteCastCommand.stop(),
      );
      expect(sent.unreachable, isTrue);
      expect(sent.ok, isFalse);
      final pair = await dead.pair(tvHost: '127.0.0.1', pin: '123456');
      expect(pair.unreachable, isTrue);
      expect(await dead.checkPaired(tvHost: '127.0.0.1', token: 'x'), isNull);
    });
  });
}

Future<({int statusCode, String body})> _rawPost(
  int port,
  String path,
  String body, {
  String? token,
}) async {
  final client = HttpClient();
  try {
    final request = await client.post('127.0.0.1', port, path);
    if (token != null) request.headers.set(remoteCastTokenHeader, token);
    request.headers.contentType = ContentType.json;
    request.write(body);
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    return (statusCode: response.statusCode, body: text);
  } finally {
    client.close(force: true);
  }
}
