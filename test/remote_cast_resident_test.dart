/// Resident mode (owner request 2026-12-01): the gate,
/// the Dart side of the service bridge, and the resident
/// notifier's contract — the stored choice is the state,
/// the service start/stop are its logged side effects,
/// and each launch while the choice is on starts the
/// service again. The native service itself is Android
/// code this suite cannot run; what is pinned here is
/// everything the Dart side decides and sends.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/remote_cast_providers.dart';
import 'package:tmhb/app/resident_service.dart';
import 'package:tmhb/core/core.dart';

class _FakeGuard implements ResidentServiceGuard {
  bool startResult = true;
  bool stopResult = true;
  Object? startError;
  int starts = 0;
  int stops = 0;
  int fronts = 0;

  @override
  Future<bool> start() async {
    starts++;
    final error = startError;
    if (error != null) throw error;
    return startResult;
  }

  @override
  Future<bool> stop() async {
    stops++;
    return stopResult;
  }

  @override
  Future<bool> bringToFront() async {
    fronts++;
    return true;
  }

  @override
  Future<bool> isRunning() async => starts > stops;
}

void main() {
  group('remoteCastResidentEnabled', () {
    test('only the TV edition on Android', () {
      expect(
        remoteCastResidentEnabled(isTvVariant: true, isAndroid: true),
        isTrue,
      );
      expect(
        remoteCastResidentEnabled(isTvVariant: true, isAndroid: false),
        isFalse,
      );
      expect(
        remoteCastResidentEnabled(isTvVariant: false, isAndroid: true),
        isFalse,
      );
      expect(
        remoteCastResidentEnabled(isTvVariant: false, isAndroid: false),
        isFalse,
      );
    });
  });

  group('NativeResidentServiceGuard', () {
    test('an unsupported platform answers false without a channel', () async {
      // No mock handler is registered: any channel call
      // would throw, so a clean false proves the gate.
      final guard = NativeResidentServiceGuard(isSupported: () => false);
      expect(await guard.start(), isFalse);
      expect(await guard.stop(), isFalse);
      expect(await guard.bringToFront(), isFalse);
      expect(await guard.isRunning(), isFalse);
    });

    test('the methods map to the bridge channel', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('tmhb-test/remote_cast_resident');
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final guard = NativeResidentServiceGuard(
        channel: channel,
        isSupported: () => true,
      );
      expect(await guard.start(), isTrue);
      expect(await guard.stop(), isTrue);
      expect(await guard.bringToFront(), isTrue);
      expect(await guard.isRunning(), isTrue);
      expect(calls, [
        'startResident',
        'stopResident',
        'bringToFront',
        'isResident',
      ]);
    });

    test('a null platform answer folds into false', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('tmhb-test/remote_cast_resident_null');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final guard = NativeResidentServiceGuard(
        channel: channel,
        isSupported: () => true,
      );
      expect(await guard.start(), isFalse);
    });
  });

  group('RemoteCastResidentNotifier', () {
    late InMemoryKeyValueStore keyValues;
    late _FakeGuard guard;

    setUp(() {
      keyValues = InMemoryKeyValueStore();
      guard = _FakeGuard();
    });

    ProviderContainer makeContainer() {
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(keyValues),
          residentServiceGuardProvider.overrideWithValue(guard),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('the default is off and touches no service', () async {
      final container = makeContainer();
      expect(container.read(remoteCastResidentProvider), isFalse);
      await container
          .read(remoteCastResidentProvider.notifier)
          .restoreService();
      expect(guard.starts, 0);
      expect(guard.stops, 0);
    });

    test('turning on persists the choice and starts the service', () async {
      final container = makeContainer();
      final notifier = container.read(remoteCastResidentProvider.notifier);
      await notifier.setEnabled(true);
      expect(container.read(remoteCastResidentProvider), isTrue);
      expect(await keyValues.read('remote_cast_resident_enabled'), 'true');
      expect(guard.starts, 1);
      expect(guard.stops, 0);
    });

    test('turning off persists the choice and stops the service', () async {
      final container = makeContainer();
      final notifier = container.read(remoteCastResidentProvider.notifier);
      await notifier.setEnabled(true);
      await notifier.setEnabled(false);
      expect(container.read(remoteCastResidentProvider), isFalse);
      expect(await keyValues.read('remote_cast_resident_enabled'), 'false');
      expect(guard.starts, 1);
      expect(guard.stops, 1);
    });

    test('a launch with the choice on starts the service again', () async {
      await keyValues.write('remote_cast_resident_enabled', 'true');
      final container = makeContainer();
      final notifier = container.read(remoteCastResidentProvider.notifier);
      await notifier.restoreService();
      expect(container.read(remoteCastResidentProvider), isTrue);
      expect(guard.starts, 1);
    });

    test('a launch with the choice off starts nothing', () async {
      await keyValues.write('remote_cast_resident_enabled', 'false');
      final container = makeContainer();
      await container
          .read(remoteCastResidentProvider.notifier)
          .restoreService();
      expect(guard.starts, 0);
    });

    test('a platform refusal is logged, not thrown, and the choice stands',
        () async {
      guard.startError = StateError('no such service');
      final container = makeContainer();
      final notifier = container.read(remoteCastResidentProvider.notifier);
      await notifier.setEnabled(true);
      expect(container.read(remoteCastResidentProvider), isTrue);
      expect(await keyValues.read('remote_cast_resident_enabled'), 'true');
      expect(guard.starts, 1);
    });
  });
}
