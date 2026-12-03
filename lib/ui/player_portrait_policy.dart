/// The portrait "watch-while-browsing" layout of the live
/// player (owner request 2026-12-03): on an Android phone
/// held upright, live viewing no longer gives the whole
/// screen to the picture. The picture sits on a 16:9 stage
/// at the top, and below it stand the channel's identity,
/// the programme now on air with its progress, a grid of
/// large pill buttons for the player's existing actions,
/// and the programme's detail text — the shape of the
/// reference screenshots the owner sent (another client's
/// live screen), rebuilt from this app's own parts.
///
/// Scope, deliberately narrow:
/// - Live viewing only. Recorded playback keeps its
///   existing screen; nothing here is wired for it.
/// - The standard variant on Android only, and only
///   while the device is portrait. The TV variant, the
///   desktop builds and iOS keep the existing full-bleed
///   picture, and turning the phone sideways returns to
///   it as well (the gate is read at build time, so the
///   layout follows the rotation on its own).
/// - The buttons are wiring to features the player
///   already has — play / pause, the caption toggle (the
///   subtitle settings of the settings screen apply, as
///   they do to the caption button in the app bar), the
///   audio track switch, the playback buffer choice, the
///   state-aware record action and fullscreen.
///   Picture-in-picture joined them once its native base
///   landed (app/picture_in_picture.dart): its button
///   stands only where the platform reports support.
///   Buttons for features this app does not have are NOT
///   placed: an in-player quality switch (the quality is
///   chosen before a viewing starts; a zap target's start
///   carries the choice, so there is nothing honest for
///   a mid-viewing button to switch), and a recording
///   timeshift toggle (no such feature exists here).
/// - A live stream in this app is unseekable by design,
///   so the bar under the programme title is a progress
///   display — how far the programme has run — not a
///   seek control. It invites no seek that would be
///   refused.
///
/// The programme data comes from the programme guide,
/// resolved by the live side the way the record action
/// resolves its on-air event (see live_screen.dart), and
/// carried into the player as a [PlayerLiveProgramme].
library;

import '../core/core.dart';
import 'epg_genre.dart';
import 'format.dart';

/// Whether the live player shows the portrait layout:
/// live viewing, the standard variant, Android, and a
/// portrait device (see the library comment for the
/// scope). The list panel and the start error keep the
/// classic body — the caller folds those in.
bool usePortraitLiveLayout({
  required bool live,
  required bool tvVariant,
  required bool isAndroid,
  required bool portrait,
}) => live && !tvVariant && isAndroid && portrait;

/// The programme now on air on the channel being
/// watched, with the one that follows it: the portrait
/// panel's programme block and detail section render
/// from this. Built by the live side from the guide's
/// events (see [PlayerLiveProgramme.fromEvents]); the
/// player asks for it when a channel becomes the watched
/// one and again when the programme's end passes.
class PlayerLiveProgramme {
  const PlayerLiveProgramme({
    required this.title,
    required this.start,
    required this.end,
    required this.broadcastingType,
    required this.serviceId,
    this.channelNumber,
    this.shortText,
    this.description,
    this.cast,
    this.extendedItems = const [],
    this.extendedText,
    this.genreLabel,
    this.nextTitle,
    this.nextStart,
    this.nextEnd,
  });

  /// Builds the programme from the guide's [current]
  /// event on its guide [channel], with [next] the
  /// event that follows it (see [nextLiveEvent]) when
  /// the guide carries one.
  factory PlayerLiveProgramme.fromEvents({
    required Channel channel,
    required EpgEvent current,
    EpgEvent? next,
  }) {
    return PlayerLiveProgramme(
      title: current.title,
      start: current.start,
      end: current.end,
      broadcastingType: channel.broadcastingType,
      serviceId: channel.serviceId,
      channelNumber: channel.channelNumber,
      shortText: current.shortText,
      description: current.description,
      cast: current.cast,
      extendedItems: current.extendedItems,
      extendedText: current.extendedText,
      genreLabel: epgGenreLabel(current.genreLevel1),
      nextTitle: next?.title,
      nextStart: next?.start,
      nextEnd: next?.end,
    );
  }

  /// The programme's title; null when the event carries
  /// none (filler / no-information events exist).
  final String? title;

  /// The programme's broadcast span.
  final DateTime start;
  final DateTime end;

  /// The guide channel's broadcast identity: what the
  /// panel matches the unit's logo maps on, so the
  /// channel's logo shows even where the viewing
  /// carries no zap targets to take the identity from.
  final int broadcastingType;
  final int serviceId;

  /// The guide channel's own channel number, in the
  /// official numbering the lists show.
  final int? channelNumber;

  /// The event's short text (its summary line).
  final String? shortText;

  /// The extended-event item labelled 番組内容.
  final String? description;

  /// The extended-event item labelled 出演者.
  final String? cast;

  /// The remaining extended-event items, in broadcast
  /// order.
  final List<EpgExtendedItem> extendedItems;

  /// The extended-event free text.
  final String? extendedText;

  /// The genre's display name, when the event carries
  /// a recognisable one.
  final String? genreLabel;

  /// The programme that follows: its title and span,
  /// all null when the guide carries no next event.
  final String? nextTitle;
  final DateTime? nextStart;
  final DateTime? nextEnd;

  /// Whether a following programme was resolved.
  bool get hasNext => nextStart != null;
}

/// The event that follows [current] in a service's
/// [events]: the earliest event starting at or after
/// [current]'s end — the normal back-to-back case — or,
/// where the guide's spans leave a gap there, the
/// earliest event starting after [current] itself.
/// Null when the guide carries nothing later.
EpgEvent? nextLiveEvent(List<EpgEvent> events, EpgEvent current) {
  EpgEvent? best;
  for (final event in events) {
    if (event.eventId == current.eventId) continue;
    if (event.start.isBefore(current.end)) continue;
    if (best == null || event.start.isBefore(best.start)) best = event;
  }
  if (best != null) return best;
  for (final event in events) {
    if (event.eventId == current.eventId) continue;
    if (!event.start.isAfter(current.start)) continue;
    if (best == null || event.start.isBefore(best.start)) best = event;
  }
  return best;
}

/// How far [now] has run through a programme's span,
/// as a 0–1 fraction for the progress display: clamped
/// at both ends, so a clock slightly outside the span
/// still paints a sane bar.
double liveProgrammeProgress({
  required DateTime start,
  required DateTime end,
  required DateTime now,
}) {
  final span = end.difference(start).inSeconds;
  if (span <= 0) return 0;
  final elapsed = now.difference(start).inSeconds;
  if (elapsed <= 0) return 0;
  if (elapsed >= span) return 1;
  return elapsed / span;
}

/// The remaining-time wording beside the programme's
/// span (`残り 20分`): the time to [end] from [now],
/// rounded to the nearest minute — the display is a
/// glance, not a countdown — and never below a minute
/// while time remains.
String liveProgrammeRemainingLabel({
  required DateTime end,
  required DateTime now,
}) {
  final seconds = end.difference(now).inSeconds;
  if (seconds <= 0) return '残り 0分';
  final rounded = ((seconds + 30) ~/ 60) * 60;
  return '残り ${formatDurationSeconds(rounded < 60 ? 60 : rounded)}';
}

/// The buffer chip's wording: how much the player
/// currently holds ahead of the play position, in
/// whole seconds (`バッファ: 1秒`). A negative report
/// (the player settling) reads as zero.
String liveBufferChipLabel(Duration buffered) =>
    'バッファ: ${buffered.isNegative ? 0 : buffered.inSeconds}秒';

/// The buffer button's wording: the standing playback
/// buffer choice, in the settings screen's own terms —
/// the standard choice named as the settings segment
/// names it, the others in seconds (`バッファ: 標準` /
/// `バッファ: 30秒`).
String liveBufferButtonLabel(int seconds) =>
    seconds == playbackBufferStandardSeconds
    ? 'バッファ: 標準'
    : 'バッファ: $seconds秒';

/// The buffer choice a press of the buffer button moves
/// to: the next of the selectable choices, wrapping
/// from the largest back to the standard value. A value
/// outside the choices (a stored value this build does
/// not know, already normalised away by the provider)
/// restarts at the standard value.
int nextLiveBufferSeconds(int current) {
  final index = playbackBufferChoicesSeconds.indexOf(current);
  if (index < 0) return playbackBufferStandardSeconds;
  return playbackBufferChoicesSeconds[(index + 1) %
      playbackBufferChoicesSeconds.length];
}
