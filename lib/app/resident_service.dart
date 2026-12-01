/// Native bridge to the TV edition's resident service
/// (owner request 2026-12-01): a hand-rolled platform
/// channel starts and stops the Android foreground
/// service that keeps this process — and with it the
/// remote cast receiver (app/remote_cast_server.dart) —
/// alive after the viewer leaves the app, asks the
/// platform to bring the app's activity back to the front
/// when a cast command arrives while the app is in the
/// background, and reads back whether the service is
/// running.
///
/// The service itself (RemoteCastResidentService) lives
/// in the TV flavor's Android source set only, declared
/// in that flavor's manifest; the standard edition's
/// build does not contain it. The platform side therefore
/// addresses it by component name, and a refusal (no such
/// service in this build, a platform denial) comes back
/// as a plain false. Like the wakelock guard (plan 35),
/// failures are NOT folded away here beyond that: the
/// caller (the resident notifier, the receiver host)
/// logs every outcome, so a start the platform ignored
/// never reads as success in the record.
///
/// On platforms with no such service (everything but
/// Android) every call reports false: there is nothing
/// to keep alive there, and the resident setting is only
/// offered on the TV edition in the first place.
library;

import 'dart:io';

import 'package:flutter/services.dart';

/// Starts, stops and queries the resident service, and
/// brings the app to the front. Every method answers
/// whether the platform confirmed the request; a false
/// is a normal outcome the caller logs, never an
/// exception the caller must expect. (A channel that is
/// missing entirely — a native build that predates this
/// bridge — still throws [MissingPluginException]; the
/// callers catch and log it the same way.)
abstract interface class ResidentServiceGuard {
  /// Starts the foreground service. Only meaningful
  /// while the app is in the foreground: Android refuses
  /// foreground-service starts from the background, and
  /// every caller here (the settings toggle, the launch
  /// restore) runs in the foreground by construction.
  Future<bool> start();

  /// Stops the foreground service.
  Future<bool> stop();

  /// Asks the platform to bring the app's activity to
  /// the front. The answer is whether the request was
  /// dispatched, not a promise the system honoured it:
  /// background activity starts are restricted on
  /// Android 10+, so the receiver host confirms the
  /// arrival through the lifecycle and holds the command
  /// until the app is resumed either way.
  Future<bool> bringToFront();

  /// Whether the service is currently running, as the
  /// platform side last recorded it.
  Future<bool> isRunning();
}

class NativeResidentServiceGuard implements ResidentServiceGuard {
  NativeResidentServiceGuard({MethodChannel? channel, bool Function()? isSupported})
    : _channel = channel ?? const MethodChannel(_channelName),
      _isSupported = isSupported ?? (() => Platform.isAndroid);

  static const String _channelName = 'com.markun.tmhb/remote_cast_resident';

  final MethodChannel _channel;
  final bool Function() _isSupported;

  @override
  Future<bool> start() async {
    if (!_isSupported()) return false;
    return await _channel.invokeMethod<bool>('startResident') ?? false;
  }

  @override
  Future<bool> stop() async {
    if (!_isSupported()) return false;
    return await _channel.invokeMethod<bool>('stopResident') ?? false;
  }

  @override
  Future<bool> bringToFront() async {
    if (!_isSupported()) return false;
    return await _channel.invokeMethod<bool>('bringToFront') ?? false;
  }

  @override
  Future<bool> isRunning() async {
    if (!_isSupported()) return false;
    return await _channel.invokeMethod<bool>('isResident') ?? false;
  }
}
