/// Pure-protocol tests for the remote playback ("cast")
/// feature: the command codec, the answer codec, the
/// pairing secrets, the lockout, and the variant gates.
/// The HTTP halves are covered separately in
/// remote_cast_io_test.dart.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/core/core.dart';

void main() {
  group('command codec', () {
    test('play_title round-trips', () {
      const command = RemoteCastCommand.playTitle(
        unitHost: '192.168.1.10',
        titleId: '1234567',
      );
      expect(RemoteCastCommand.tryDecode(command.encode()), command);
    });

    test('play_live round-trips', () {
      const command = RemoteCastCommand.playLive(
        unitHost: 'nasne.local',
        networkId: 7880,
        transportStreamId: 7880,
        serviceId: 1024,
      );
      expect(RemoteCastCommand.tryDecode(command.encode()), command);
    });

    test('stop round-trips', () {
      const command = RemoteCastCommand.stop();
      expect(RemoteCastCommand.tryDecode(command.encode()), command);
    });

    test('rejects a non-JSON body', () {
      expect(RemoteCastCommand.tryDecode('not json'), isNull);
      expect(RemoteCastCommand.tryDecode(''), isNull);
    });

    test('rejects an unknown version and an unknown type', () {
      expect(
        RemoteCastCommand.tryDecode('{"v":2,"type":"stop"}'),
        isNull,
      );
      expect(
        RemoteCastCommand.tryDecode('{"v":1,"type":"explode"}'),
        isNull,
      );
      expect(RemoteCastCommand.tryDecode('{"type":"stop"}'), isNull);
    });

    test('rejects a play_title missing its target', () {
      expect(
        RemoteCastCommand.tryDecode('{"v":1,"type":"play_title","unit":"h"}'),
        isNull,
      );
      expect(
        RemoteCastCommand.tryDecode(
          '{"v":1,"type":"play_title","unit":"","titleId":"1"}',
        ),
        isNull,
      );
      expect(
        RemoteCastCommand.tryDecode(
          '{"v":1,"type":"play_title","unit":"h","titleId":42}',
        ),
        isNull,
      );
    });

    test('rejects a play_live with a mistyped triple field', () {
      expect(
        RemoteCastCommand.tryDecode(
          '{"v":1,"type":"play_live","unit":"h","networkId":"7880",'
          '"transportStreamId":7880,"serviceId":1024}',
        ),
        isNull,
      );
      expect(
        RemoteCastCommand.tryDecode(
          '{"v":1,"type":"play_live","unit":"h","networkId":7880,'
          '"transportStreamId":7880}',
        ),
        isNull,
      );
    });
  });

  group('answer codec', () {
    test('an ok answer decodes as ok', () {
      final body = encodeRemoteCastAnswer(ok: true);
      final answer = decodeRemoteCastAnswer(200, body);
      expect(answer.ok, isTrue);
      expect(answer.error, isNull);
    });

    test('a failure answer carries its kind', () {
      final body = encodeRemoteCastAnswer(
        ok: false,
        error: RemoteCastError.titleNotFound,
      );
      final answer = decodeRemoteCastAnswer(404, body);
      expect(answer.ok, isFalse);
      expect(answer.error, RemoteCastError.titleNotFound);
    });

    test('an ok body under a failure status is not ok', () {
      final answer = decodeRemoteCastAnswer(500, '{"ok":true}');
      expect(answer.ok, isFalse);
    });

    test('an unparseable body falls back to the status', () {
      expect(
        decodeRemoteCastAnswer(401, '<html>denied</html>').error,
        RemoteCastError.unauthorized,
      );
      expect(
        decodeRemoteCastAnswer(400, '').error,
        RemoteCastError.badRequest,
      );
      expect(
        decodeRemoteCastAnswer(404, '').error,
        RemoteCastError.notFound,
      );
      expect(
        decodeRemoteCastAnswer(502, '').error,
        RemoteCastError.unknown,
      );
    });

    test('a pair answer yields its token; other bodies do not', () {
      expect(
        remoteCastTokenFromPairBody(encodeRemoteCastPairAnswer('abc123')),
        'abc123',
      );
      expect(
        remoteCastTokenFromPairBody(encodeRemoteCastAnswer(ok: true)),
        isNull,
      );
      expect(
        remoteCastTokenFromPairBody(
          encodeRemoteCastAnswer(
            ok: false,
            error: RemoteCastError.pinMismatch,
          ),
        ),
        isNull,
      );
      expect(remoteCastTokenFromPairBody('junk'), isNull);
    });
  });

  group('pairing secrets', () {
    test('PIN format is exactly six digits, leading zeros kept', () {
      expect(isRemoteCastPinFormat('012345'), isTrue);
      expect(isRemoteCastPinFormat('12345'), isFalse);
      expect(isRemoteCastPinFormat('1234567'), isFalse);
      expect(isRemoteCastPinFormat('12345a'), isFalse);
      expect(isRemoteCastPinFormat(''), isFalse);
    });

    test('a generated PIN always has the format', () {
      final random = Random(42);
      for (var i = 0; i < 200; i++) {
        expect(isRemoteCastPinFormat(generateRemoteCastPin(random)), isTrue);
      }
    });

    test('a generated token is 64 hex characters and varies', () {
      final random = Random(7);
      final a = generateRemoteCastToken(random);
      final b = generateRemoteCastToken(random);
      expect(a.length, 64);
      expect(RegExp(r'^[0-9a-f]+$').hasMatch(a), isTrue);
      expect(a, isNot(b));
    });

    test('secret comparison', () {
      expect(remoteCastSecretEquals('token-a', 'token-a'), isTrue);
      expect(remoteCastSecretEquals('token-a', 'token-b'), isFalse);
      expect(remoteCastSecretEquals('token-a', 'token-aa'), isFalse);
      expect(remoteCastSecretEquals('', ''), isTrue);
    });
  });

  group('pair guard', () {
    final t0 = DateTime(2026, 12, 1, 20);

    test('locks after the failure limit, for the lock duration', () {
      final guard = RemoteCastPairGuard(
        maxFailures: 3,
        lockDuration: const Duration(seconds: 60),
      );
      guard.recordFailure(t0);
      guard.recordFailure(t0);
      expect(guard.isLocked(t0), isFalse);
      guard.recordFailure(t0);
      expect(guard.isLocked(t0), isTrue);
      expect(guard.isLocked(t0.add(const Duration(seconds: 59))), isTrue);
      expect(guard.isLocked(t0.add(const Duration(seconds: 61))), isFalse);
    });

    test('a success clears the failure count', () {
      final guard = RemoteCastPairGuard(maxFailures: 3);
      guard.recordFailure(t0);
      guard.recordFailure(t0);
      guard.recordSuccess();
      guard.recordFailure(t0);
      guard.recordFailure(t0);
      expect(guard.isLocked(t0), isFalse);
    });

    test('the count restarts after a lock', () {
      final guard = RemoteCastPairGuard(
        maxFailures: 2,
        lockDuration: const Duration(seconds: 30),
      );
      guard.recordFailure(t0);
      guard.recordFailure(t0);
      expect(guard.isLocked(t0), isTrue);
      final after = t0.add(const Duration(seconds: 31));
      guard.recordFailure(after);
      expect(guard.isLocked(after), isFalse);
    });
  });

  group('gates', () {
    test('the receiver is the TV edition only', () {
      expect(remoteCastReceiverEnabled(isTvVariant: true), isTrue);
      expect(remoteCastReceiverEnabled(isTvVariant: false), isFalse);
    });

    test('the sender is the Android standard edition only', () {
      expect(
        remoteCastSenderEnabled(isTvVariant: false, isAndroid: true),
        isTrue,
      );
      expect(
        remoteCastSenderEnabled(isTvVariant: true, isAndroid: true),
        isFalse,
      );
      expect(
        remoteCastSenderEnabled(isTvVariant: false, isAndroid: false),
        isFalse,
      );
    });
  });
}
