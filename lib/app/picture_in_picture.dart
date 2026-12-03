/// Picture-in-Picture for live viewing (owner request
/// 2026-12-03): the portrait live layout's PinP button
/// shrinks the activity into Android's floating PiP
/// window, so the broadcast keeps playing over other
/// apps. This file is the Dart side of the bridge: a
/// hand-rolled platform channel asks the platform
/// whether PiP is available and to enter it, and the
/// platform reports the mode going on and off over the
/// same channel, which the in-PiP state provider below
/// republishes for the player screen (the screen drops
/// its panels while the window is picture-only and
/// restores them on the way back).
///
/// The platform side lives in MainActivity: PiP is an
/// API 26 feature and the device must advertise it, and
/// the manifest declaration that lets the platform
/// honour an entry request is in the standard flavor's
/// overlay — the TV edition declares no PiP and its
/// devices do not advertise the feature, so every call
/// answers false there. Entry is button-started only:
/// nothing auto-enters when the viewer presses home.
///
/// Failures are NOT folded away in the guard beyond the
/// platform's own answer: a refusal is a plain false
/// (a normal outcome the caller logs), and a channel
/// that is missing entirely — a native build that
/// predates this bridge — still throws
/// [MissingPluginException]; the notifier folds that
/// into false and the player screen logs the outcome,
/// the resident bridge's way (see resident_service.dart).
/// Off Android every call reports unsupported / false:
/// there is no PiP window to enter there.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The platform bridge behind picture-in-picture: the
/// support query, the entry request, and the mode-change
/// reports. Mode changes are pushed, not polled — the
/// platform knows the moment the window shrinks and the
/// moment it comes back, and a poll would learn both
/// late.
abstract interface class PictureInPictureGuard {
  /// Whether this device and build can enter PiP at
  /// all (Android with the feature, the standard
  /// edition's declaration in place).
  Future<bool> isSupported();

  /// Asks the platform to enter PiP now. The answer is
  /// whether the platform accepted the request, not a
  /// promise the window shrank: the mode change itself
  /// arrives through the mode-change handler.
  Future<bool> enter();

  /// Registers the one handler mode changes are
  /// reported to, replacing any previous one; null
  /// unregisters. The argument is the mode after the
  /// change: true while the window is the PiP window.
  void setModeChangeHandler(void Function(bool inPictureInPicture)? handler);
}

class NativePictureInPictureGuard implements PictureInPictureGuard {
  NativePictureInPictureGuard({
    MethodChannel? channel,
    bool Function()? isSupported,
  }) : _channel = channel ?? const MethodChannel(_channelName),
       _isSupported = isSupported ?? (() => Platform.isAndroid) {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const String _channelName = 'com.markun.tmhb/picture_in_picture';

  final MethodChannel _channel;
  final bool Function() _isSupported;

  void Function(bool inPictureInPicture)? _modeChangeHandler;

  /// The platform's mode reports: the only calls the
  /// native side makes on this channel. Anything else
  /// is not implemented, the bridge's convention.
  Future<Object?> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onPictureInPictureModeChanged':
        final inPip = call.arguments;
        if (inPip is bool) _modeChangeHandler?.call(inPip);
        return null;
      default:
        throw MissingPluginException(
          'no PiP bridge method ${call.method}',
        );
    }
  }

  @override
  Future<bool> isSupported() async {
    if (!_isSupported()) return false;
    return await _channel.invokeMethod<bool>('isSupported') ?? false;
  }

  @override
  Future<bool> enter() async {
    if (!_isSupported()) return false;
    return await _channel.invokeMethod<bool>('enter') ?? false;
  }

  @override
  void setModeChangeHandler(
    void Function(bool inPictureInPicture)? handler,
  ) {
    _modeChangeHandler = handler;
  }
}

/// The single platform bridge, app-wide: the mode state
/// below and the player screen's support query share it,
/// so the mode-change handler has exactly one owner.
final pictureInPictureGuardProvider = Provider<PictureInPictureGuard>(
  (ref) => NativePictureInPictureGuard(),
);

/// Whether the activity is currently in the PiP window,
/// as the platform last reported it. The player screen
/// watches this to minimise its UI to the picture alone
/// while the window floats, and to restore the full
/// screen when the viewer brings the window back.
final inPictureInPictureProvider =
    NotifierProvider<InPictureInPictureNotifier, bool>(
      InPictureInPictureNotifier.new,
    );

class InPictureInPictureNotifier extends Notifier<bool> {
  @override
  bool build() {
    final guard = ref.watch(pictureInPictureGuardProvider);
    guard.setModeChangeHandler((inPip) => state = inPip);
    ref.onDispose(() => guard.setModeChangeHandler(null));
    return false;
  }

  /// The portrait panel's PinP button: asks the platform
  /// to enter PiP and answers whether it accepted. A
  /// bridge failure (a native build predating the
  /// channel) folds into false here; the caller logs the
  /// outcome either way, so a request the platform
  /// ignored never reads as success in the record. The
  /// state itself only moves when the platform reports
  /// the mode change — an accepted request that the
  /// system then drops leaves the state, correctly, off.
  Future<bool> enter() async {
    try {
      return await ref.read(pictureInPictureGuardProvider).enter();
    } catch (_) {
      return false;
    }
  }
}
