/// Providers for remote playback (owner request
/// 2026-12-01): the variant gates, the TV side's pairing
/// state, the phone side's registered TV, and the sender
/// client.
///
/// Both sides persist in the key-value store. The values
/// are a PIN and a pairing token — pairing material for
/// this app's own LAN protocol, not DTCP-IP credentials;
/// the DTCP-IP pair's vault rule (AGENTS.md §5) is about
/// that pair, which never touches this feature at all.
/// Neither value is ever logged.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/core.dart';
import 'providers.dart';
import 'remote_cast_client.dart';
import 'resident_service.dart';
import 'variant.dart';

/// Whether this process receives cast commands (the TV
/// edition). See [remoteCastReceiverEnabled].
final remoteCastReceiverEnabledProvider = Provider<bool>(
  (ref) => remoteCastReceiverEnabled(
    isTvVariant: ref.watch(appVariantProvider).isTv,
  ),
);

/// Whether this process offers the cast sender UI (the
/// Android standard edition). See [remoteCastSenderEnabled].
final remoteCastSenderEnabledProvider = Provider<bool>(
  (ref) => remoteCastSenderEnabled(
    isTvVariant: ref.watch(appVariantProvider).isTv,
    isAndroid: Platform.isAndroid,
  ),
);

/// The TV side's pairing state, for the settings display:
/// the PIN to read out to the phone, and whether a phone
/// has paired.
class RemoteCastPairingState {
  const RemoteCastPairingState({this.pin, this.paired = false});

  final String? pin;
  final bool paired;
}

/// The TV side's pairing material, backed by the
/// key-value store.
///
/// The notifier's async methods read and write the store
/// directly — the store is the authority, the state is a
/// display copy — so the receiver server's callbacks are
/// correct regardless of when the settings screen first
/// watches the state. Mutations await the initial restore
/// before applying, the lost-update guard the other
/// key-value notifiers keep.
class RemoteCastPairingNotifier extends Notifier<RemoteCastPairingState> {
  static const _pinKey = 'remote_cast_pin';
  static const _tokenKey = 'remote_cast_token';

  Future<void>? _load;
  final Random _random = Random.secure();

  @override
  RemoteCastPairingState build() {
    final store = ref.watch(keyValueStoreProvider);
    _load = Future.microtask(() async {
      final pin = await store.read(_pinKey);
      final token = await store.read(_tokenKey);
      state = RemoteCastPairingState(pin: pin, paired: token != null);
    });
    return const RemoteCastPairingState();
  }

  KeyValueStore get _store => ref.read(keyValueStoreProvider);

  /// The PIN to show for pairing, generating and
  /// persisting one when none exists yet. A stored value
  /// that is not a well-formed PIN (a corrupt store) is
  /// replaced rather than shown.
  Future<String> ensurePin() async {
    await _load;
    final existing = await _store.read(_pinKey);
    if (existing != null && isRemoteCastPinFormat(existing)) {
      state = RemoteCastPairingState(pin: existing, paired: state.paired);
      return existing;
    }
    final pin = generateRemoteCastPin(_random);
    await _store.write(_pinKey, pin);
    state = RemoteCastPairingState(pin: pin, paired: state.paired);
    return pin;
  }

  /// The PIN a pair attempt must match, or null when none
  /// has been generated (attempts then fail closed).
  Future<String?> currentPin() async {
    await _load;
    return _store.read(_pinKey);
  }

  /// The token a past pairing issued, or null when no
  /// phone is paired (commands then fail closed).
  Future<String?> currentToken() async {
    await _load;
    return _store.read(_tokenKey);
  }

  /// Issues and persists a fresh token for a phone that
  /// just proved the PIN. Any earlier token stops working:
  /// one paired phone at a time in v1.
  Future<String> issueToken() async {
    await _load;
    final token = generateRemoteCastToken(_random);
    await _store.write(_tokenKey, token);
    state = RemoteCastPairingState(pin: state.pin, paired: true);
    return token;
  }

  /// Unpairs the phone and rotates the PIN: the old token
  /// stops working at once, and the old PIN can no longer
  /// pair a new phone.
  Future<void> resetPairing() async {
    await _load;
    await _store.delete(_tokenKey);
    final pin = generateRemoteCastPin(_random);
    await _store.write(_pinKey, pin);
    state = RemoteCastPairingState(pin: pin, paired: false);
  }
}

final remoteCastPairingProvider =
    NotifierProvider<RemoteCastPairingNotifier, RemoteCastPairingState>(
      RemoteCastPairingNotifier.new,
    );

/// A TV the phone has paired with: its LAN address and
/// the token the pairing issued.
class RemoteCastTarget {
  const RemoteCastTarget({required this.host, required this.token});

  final String host;
  final String token;

  Map<String, Object?> toJson() => {'host': host, 'token': token};

  String encode() => jsonEncode(toJson());

  /// Parses a stored value; null when it is absent,
  /// corrupt, or incomplete — a broken registration reads
  /// as "no TV registered", never as a half-target a send
  /// would aim at.
  static RemoteCastTarget? decode(String? raw) {
    if (raw == null) return null;
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final host = json['host'];
    final token = json['token'];
    if (host is String &&
        host.isNotEmpty &&
        token is String &&
        token.isNotEmpty) {
      return RemoteCastTarget(host: host, token: token);
    }
    return null;
  }
}

/// The phone side's registered TV, backed by the
/// key-value store. One TV at a time in v1.
class RemoteCastTargetNotifier extends Notifier<RemoteCastTarget?> {
  static const _key = 'remote_cast_target';

  Future<void>? _load;

  @override
  RemoteCastTarget? build() {
    final store = ref.watch(keyValueStoreProvider);
    _load = Future.microtask(() async {
      final restored = RemoteCastTarget.decode(await store.read(_key));
      if (restored != null && state == null) state = restored;
    });
    return null;
  }

  Future<void> register(RemoteCastTarget target) async {
    await _load;
    state = target;
    await ref.read(keyValueStoreProvider).write(_key, target.encode());
  }

  Future<void> clear() async {
    await _load;
    state = null;
    await ref.read(keyValueStoreProvider).delete(_key);
  }
}

final remoteCastTargetProvider =
    NotifierProvider<RemoteCastTargetNotifier, RemoteCastTarget?>(
      RemoteCastTargetNotifier.new,
    );

/// The sender client (phone side).
final remoteCastClientProvider = Provider<RemoteCastClient>(
  (ref) => RemoteCastClient(),
);

/// Whether resident mode can run in this process (the TV
/// edition on Android). See [remoteCastResidentEnabled].
final remoteCastResidentEnabledProvider = Provider<bool>(
  (ref) => remoteCastResidentEnabled(
    isTvVariant: ref.watch(appVariantProvider).isTv,
    isAndroid: Platform.isAndroid,
  ),
);

/// The resident service bridge (TV edition).
final residentServiceGuardProvider = Provider<ResidentServiceGuard>(
  (ref) => NativeResidentServiceGuard(),
);

/// The viewer's resident-mode choice (TV edition): while
/// on, a foreground service keeps this process — and with
/// it the cast receiver — alive after the viewer leaves
/// the app, so a phone can cast without the TV app being
/// on screen (owner request 2026-12-01).
///
/// The stored choice is the state; the service's start
/// and stop are side effects of changing it, and of each
/// launch while it is on ([restoreService], called by the
/// receiver host next to the server start). Every side
/// effect's outcome is logged, never hidden: a start the
/// platform refused leaves the choice standing — the
/// next launch retries it — and the log says so.
class RemoteCastResidentNotifier extends Notifier<bool> {
  static const _key = 'remote_cast_resident_enabled';

  Future<void>? _load;

  @override
  bool build() {
    final store = ref.watch(keyValueStoreProvider);
    _load = Future.microtask(() async {
      final value = await store.read(_key);
      if (value == 'true' && !state) state = true;
    });
    return false;
  }

  /// Applies the viewer's choice from the settings
  /// toggle: persisted first (awaited — a choice the
  /// process dies before writing would silently revert
  /// the resident mode the viewer just asked for), then
  /// the service is started or stopped to match.
  Future<void> setEnabled(bool enabled) async {
    await _load;
    state = enabled;
    await ref.read(keyValueStoreProvider).write(_key, '$enabled');
    if (enabled) {
      await _startService('toggle on');
    } else {
      await _stopService();
    }
  }

  /// Starts the service when the stored choice is on.
  /// Called once per launch by the receiver host: the
  /// service does not survive a process death (it is not
  /// sticky — a resurrected service without this process's
  /// receiver would only pretend to listen), so each
  /// launch while the choice is on starts it again. The
  /// app is in the foreground at that point, which is
  /// what Android asks of a foreground-service start.
  Future<void> restoreService() async {
    await _load;
    if (state) await _startService('launch restore');
  }

  Future<void> _startService(String why) async {
    final guard = ref.read(residentServiceGuardProvider);
    try {
      final started = await guard.start();
      _log('start ($why) answered $started');
    } catch (e) {
      _log('start ($why) failed ($e)');
    }
  }

  Future<void> _stopService() async {
    final guard = ref.read(residentServiceGuardProvider);
    try {
      final stopped = await guard.stop();
      _log('stop answered $stopped');
    } catch (e) {
      _log('stop failed ($e)');
    }
  }

  void _log(String message) {
    ref.read(diagLogProvider)(
      DiagCategory.ui,
      'remote cast resident: $message',
    );
  }
}

final remoteCastResidentProvider =
    NotifierProvider<RemoteCastResidentNotifier, bool>(
      RemoteCastResidentNotifier.new,
    );
