/// Remote playback ("cast") between two copies of this app
/// (owner request 2026-12-01): the viewer browses on the
/// phone (Android standard edition) and taps TVで再生; the
/// TV edition, running on the Fire TV, receives a small
/// command over the LAN and starts the same playback it
/// would have started from a local tap.
///
/// This file is the protocol's pure half: the wire shapes,
/// the pairing secrets' generation and comparison, and the
/// failed-pairing lockout. It carries no dart:io and no
/// Flutter, so every rule here is unit-testable. The HTTP
/// halves live in app/remote_cast_server.dart (TV side) and
/// app/remote_cast_client.dart (phone side).
///
/// What travels on the wire is only ever a unit's address
/// and a title / channel identifier, plus the pairing
/// token. DTCP-IP credential material never leaves the
/// device that holds it (AGENTS.md §5): the TV plays with
/// its own imported pair, exactly as for a local tap.
library;

import 'dart:convert';
import 'dart:math';

/// The port the TV edition listens on for cast commands.
///
/// 49317 sits in the IANA dynamic / private range
/// (49152–65535), which no registered service is assigned:
/// it cannot collide with a well-known port by assignment,
/// and in practice it also clears the ports this app's
/// world already uses — the nasne's 58888 / 64230, adb's
/// 5555, the common alt-HTTP 8080 / 8888, and Mirakurun's
/// 40772 on the owner's LAN.
const int remoteCastPort = 49317;

/// HTTP paths of the cast endpoints.
const String remoteCastPairPath = '/pair';
const String remoteCastCommandPath = '/command';
const String remoteCastStatusPath = '/status';

/// Header that carries the pairing token on /command and
/// /status requests.
const String remoteCastTokenHeader = 'x-remote-cast-token';

/// The protocol version stamped into every command body;
/// a body of any other version is rejected as malformed,
/// so a future shape change never half-applies.
const int remoteCastProtocolVersion = 1;

/// Whether the cast receiver runs in this process: the TV
/// edition only. The standard edition never listens — a
/// phone is not a cast target in v1.
bool remoteCastReceiverEnabled({required bool isTvVariant}) => isTvVariant;

/// Whether the cast sender UI shows in this process: the
/// Android standard edition only (the owner's scope for
/// the feature). The TV edition is Android too, so the
/// variant half of the gate is what keeps the sender off
/// the TV; the platform half keeps it off the desktops
/// and iOS, whose sending is out of v1 scope.
bool remoteCastSenderEnabled({
  required bool isTvVariant,
  required bool isAndroid,
}) => isAndroid && !isTvVariant;

/// Whether resident mode can run in this process: the TV
/// edition on Android. Resident mode keeps the TV
/// edition's process — and with it the cast receiver —
/// alive after the viewer leaves the app, through an
/// Android foreground service (app/resident_service.dart).
/// The standard edition never receives, so it has nothing
/// to keep alive; the service is an Android platform
/// piece, so other platforms are out as well.
bool remoteCastResidentEnabled({
  required bool isTvVariant,
  required bool isAndroid,
}) => isTvVariant && isAndroid;

/// The three commands v1 accepts.
enum RemoteCastCommandType { playTitle, playLive, stop }

/// One cast command, as it travels in a /command body.
///
/// A play-title command names its target by the unit's
/// host (the address the phone registered the nasne
/// under — the TV matches it against its own registration
/// list) and the recorded title's id on that unit. A
/// play-live command names the channel by its broadcast
/// triple, the same (networkId, transportStreamId,
/// serviceId) identity the rest of the app keys channels
/// by. Nothing else is sent: no URLs, no resources, and
/// above all no credential material — the TV resolves the
/// identifiers against the unit itself and plays with its
/// own pair.
class RemoteCastCommand {
  const RemoteCastCommand._({
    required this.type,
    this.unitHost,
    this.titleId,
    this.networkId,
    this.transportStreamId,
    this.serviceId,
  });

  const RemoteCastCommand.playTitle({
    required String unitHost,
    required String titleId,
  }) : this._(
         type: RemoteCastCommandType.playTitle,
         unitHost: unitHost,
         titleId: titleId,
       );

  const RemoteCastCommand.playLive({
    required String unitHost,
    required int networkId,
    required int transportStreamId,
    required int serviceId,
  }) : this._(
         type: RemoteCastCommandType.playLive,
         unitHost: unitHost,
         networkId: networkId,
         transportStreamId: transportStreamId,
         serviceId: serviceId,
       );

  const RemoteCastCommand.stop() : this._(type: RemoteCastCommandType.stop);

  final RemoteCastCommandType type;

  /// The nasne's host as registered (play commands only).
  final String? unitHost;

  /// The recorded title's id on that unit (play-title only).
  final String? titleId;

  /// The channel's broadcast triple (play-live only).
  final int? networkId;
  final int? transportStreamId;
  final int? serviceId;

  Map<String, Object?> toJson() => {
    'v': remoteCastProtocolVersion,
    'type': switch (type) {
      RemoteCastCommandType.playTitle => 'play_title',
      RemoteCastCommandType.playLive => 'play_live',
      RemoteCastCommandType.stop => 'stop',
    },
    if (unitHost != null) 'unit': unitHost,
    if (titleId != null) 'titleId': titleId,
    if (networkId != null) 'networkId': networkId,
    if (transportStreamId != null) 'transportStreamId': transportStreamId,
    if (serviceId != null) 'serviceId': serviceId,
  };

  String encode() => jsonEncode(toJson());

  /// Parses a decoded JSON value into a command, or null
  /// when it is not a well-formed v1 command. Strict on
  /// purpose: a play command missing its target, or with
  /// a mistyped field, is malformed — never half-applied.
  static RemoteCastCommand? tryParse(Object? json) {
    if (json is! Map) return null;
    if (json['v'] != remoteCastProtocolVersion) return null;
    String? nonEmptyString(String key) {
      final value = json[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    int? intField(String key) {
      final value = json[key];
      return value is int ? value : null;
    }

    switch (json['type']) {
      case 'play_title':
        final unit = nonEmptyString('unit');
        final titleId = nonEmptyString('titleId');
        if (unit == null || titleId == null) return null;
        return RemoteCastCommand.playTitle(unitHost: unit, titleId: titleId);
      case 'play_live':
        final unit = nonEmptyString('unit');
        final networkId = intField('networkId');
        final transportStreamId = intField('transportStreamId');
        final serviceId = intField('serviceId');
        if (unit == null ||
            networkId == null ||
            transportStreamId == null ||
            serviceId == null) {
          return null;
        }
        return RemoteCastCommand.playLive(
          unitHost: unit,
          networkId: networkId,
          transportStreamId: transportStreamId,
          serviceId: serviceId,
        );
      case 'stop':
        return const RemoteCastCommand.stop();
      default:
        return null;
    }
  }

  /// Decodes a request body into a command; null when the
  /// body is not JSON or not a well-formed command.
  static RemoteCastCommand? tryDecode(String body) {
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      return null;
    }
    return tryParse(json);
  }

  @override
  bool operator ==(Object other) =>
      other is RemoteCastCommand &&
      other.type == type &&
      other.unitHost == unitHost &&
      other.titleId == titleId &&
      other.networkId == networkId &&
      other.transportStreamId == transportStreamId &&
      other.serviceId == serviceId;

  @override
  int get hashCode => Object.hash(
    type,
    unitHost,
    titleId,
    networkId,
    transportStreamId,
    serviceId,
  );

  @override
  String toString() => 'RemoteCastCommand(${toJson()})';
}

/// The failure kinds a cast endpoint answers with. The
/// wire name is what travels in the response body's
/// `error` field; the phone turns it back into user-facing
/// wording, so a failure is never silent on either side.
enum RemoteCastError {
  badRequest('bad_request'),
  unauthorized('unauthorized'),
  pinMismatch('pin_mismatch'),
  pairLocked('pair_locked'),
  notFound('not_found'),
  unitNotFound('unit_not_found'),
  titleNotFound('title_not_found'),
  channelNotFound('channel_not_found'),
  serverError('server_error'),

  /// Client-side only: the TV answered something this
  /// build cannot classify (or nothing classifiable). It
  /// is never sent on the wire.
  unknown('unknown');

  const RemoteCastError(this.wireName);

  final String wireName;

  static RemoteCastError? fromWireName(Object? value) {
    if (value is! String) return null;
    for (final error in values) {
      if (error.wireName == value) return error;
    }
    return null;
  }
}

/// The JSON body every cast endpoint answers with:
/// `{"ok":true}` on success (a successful pair adds the
/// issued `token`), `{"ok":false,"error":"…"}` on failure.
String encodeRemoteCastAnswer({required bool ok, RemoteCastError? error}) {
  return jsonEncode({
    'ok': ok,
    if (!ok) 'error': (error ?? RemoteCastError.unknown).wireName,
  });
}

/// The JSON body of a successful pair answer: the ok
/// shape plus the token the phone stores for its later
/// commands.
String encodeRemoteCastPairAnswer(String token) =>
    jsonEncode({'ok': true, 'token': token});

/// What the phone makes of an answer: whether it worked,
/// and the failure kind when it did not. [statusCode] is
/// the HTTP status; the body refines it when it parses,
/// and the status alone classifies when it does not (an
/// intermediary's error page, a truncated body).
class RemoteCastAnswer {
  const RemoteCastAnswer({required this.ok, this.error});

  final bool ok;
  final RemoteCastError? error;
}

RemoteCastAnswer decodeRemoteCastAnswer(int statusCode, String body) {
  Object? json;
  try {
    json = jsonDecode(body);
  } on FormatException {
    json = null;
  }
  if (json is Map && json['ok'] == true && statusCode == 200) {
    return const RemoteCastAnswer(ok: true);
  }
  final fromBody = json is Map
      ? RemoteCastError.fromWireName(json['error'])
      : null;
  if (fromBody != null) return RemoteCastAnswer(ok: false, error: fromBody);
  return RemoteCastAnswer(
    ok: false,
    error: switch (statusCode) {
      400 => RemoteCastError.badRequest,
      401 => RemoteCastError.unauthorized,
      404 => RemoteCastError.notFound,
      429 => RemoteCastError.pairLocked,
      _ => RemoteCastError.unknown,
    },
  );
}

/// The token a successful pair answer carries, or null
/// when the body does not hold one (a failed pair, a
/// non-pair answer).
String? remoteCastTokenFromPairBody(String body) {
  final Object? json;
  try {
    json = jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (json is Map && json['ok'] == true) {
    final token = json['token'];
    if (token is String && token.isNotEmpty) return token;
  }
  return null;
}

/// The pairing PIN's shape: exactly six ASCII digits.
/// Leading zeros are significant — the PIN is a string,
/// never a number.
bool isRemoteCastPinFormat(String value) =>
    value.length == 6 &&
    value.codeUnits.every((c) => c >= 0x30 && c <= 0x39);

/// A fresh pairing PIN. [random] is injected so tests can
/// pin the output; production passes Random.secure().
String generateRemoteCastPin(Random random) =>
    random.nextInt(1000000).toString().padLeft(6, '0');

/// A fresh pairing token: 32 random bytes as hex. Long
/// enough that guessing is not a path in, on a LAN where
/// the token is the only thing standing between a paired
/// phone and anyone else who can reach the TV.
String generateRemoteCastToken(Random random) {
  final bytes = List<int>.generate(32, (_) => random.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// Compares two secrets without an early exit, so the
/// comparison's timing does not leak where they diverge.
/// (The PIN check goes through this too, though its real
/// defence is the lockout below; the token's 256 bits are
/// what this protects.)
bool remoteCastSecretEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

/// The failed-pairing lockout: after [maxFailures]
/// consecutive wrong PINs, pairing refuses further
/// attempts for [lockDuration]. A six-digit PIN is
/// guessable in principle; the lockout is what makes
/// guessing it over the LAN impractical. Pure state with
/// the time passed in, so the rule is unit-testable.
class RemoteCastPairGuard {
  RemoteCastPairGuard({
    this.maxFailures = 5,
    this.lockDuration = const Duration(seconds: 60),
  });

  final int maxFailures;
  final Duration lockDuration;

  int _consecutiveFailures = 0;
  DateTime? _lockedUntil;

  /// Whether a pair attempt at [now] is refused outright.
  bool isLocked(DateTime now) {
    final until = _lockedUntil;
    return until != null && now.isBefore(until);
  }

  /// Records a wrong PIN at [now]; reaching the limit
  /// starts the lock and resets the count, so the window
  /// after a lock starts from zero again.
  void recordFailure(DateTime now) {
    _consecutiveFailures++;
    if (_consecutiveFailures >= maxFailures) {
      _lockedUntil = now.add(lockDuration);
      _consecutiveFailures = 0;
    }
  }

  /// Records a successful pairing: the count and any
  /// (already expired) lock clear.
  void recordSuccess() {
    _consecutiveFailures = 0;
    _lockedUntil = null;
  }
}
