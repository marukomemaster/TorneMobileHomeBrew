/// The all-channel programme strip of the live player
/// (owner request 2026-12-03): while the player controls
/// are up, a band of cards stands at the bottom of the
/// picture — every channel of the band being watched,
/// each card carrying the channel's logo, number and
/// name and the programme on it, the watched channel
/// highlighted, a tap moving the viewing to that
/// channel. The shape is the reference screenshot the
/// owner sent (another client's player, its
/// 全チャンネル番組表 strip), rebuilt from this app's own
/// parts:
///
/// - The channels are the player's zap targets, in the
///   live list's order — the list the live side built
///   with the subchannel setting and the viewer's
///   not-watched channels already applied, so the strip
///   walks exactly the channels the viewer sees, and a
///   hidden channel is never offered here either.
/// - The programmes come from the programme guide, the
///   way the portrait layout resolves the watched
///   channel's programme (see player_portrait_policy),
///   asked of every channel: each zap target carries
///   that query already. The strip's 今 / 次 switch
///   chooses between the programme on air and the one
///   that follows it, both from the same answer.
/// - The strip covers the band being watched only. The
///   player carries no other band's channels — a zap
///   target is a start the live side built for its own
///   band — so there is nothing honest for a band
///   switch inside the player to start; the band's name
///   stands in the strip's header as a label, the way
///   the reference names its band. Moving bands stays
///   with the channel list, as before.
/// - The strip rides the stock controls' show-and-fade
///   the way the chapter ticks do (see
///   _ChapterTicksOverlay in player_screen.dart): a
///   pointer over the picture raises it, and it fades
///   on the controls' own hover duration. It stands
///   clear of the controls' bottom bars, by the same
///   geometry the ticks locate the seek bar with (see
///   player_chapter_policy).
/// - The TV variant does not show the strip. Its
///   controls are remote-driven, and an auto-hiding
///   pointer strip would fight the remote's focus
///   movement; the TV keeps its channel menu and
///   standing panel for moving channels. The two-pane
///   layout's open channel panel likewise suppresses
///   the strip — the list is already on screen there —
///   as do picture-in-picture (the window is the
///   picture alone) and the interruption banner (its
///   buttons own the picture's bottom edge then).
library;

import '../app/bs_epg_providers.dart';
import '../app/cs_epg_providers.dart';
import '../app/state.dart';
import 'format.dart';
import 'player_portrait_policy.dart';

/// Which programme the strip's cards show: the one on
/// air now （今）, or the one that follows it （次）.
enum ChannelStripProgrammeMode { current, next }

/// The strip cards' fixed width, and the gap between
/// them: every card the same size, so the row reads as
/// a table of channels whatever a card carries.
const double channelStripCardWidth = 156;

/// The horizontal gap between two strip cards.
const double channelStripCardSpacing = 8;

/// The strip cards' fixed height: identity row,
/// two title lines, the time line and the progress
/// track, at the sizes the card paints them.
const double channelStripCardHeight = 104;

/// The strip list's horizontal padding: the first and
/// last cards stand this far from the picture's edges.
const double channelStripListPadding = 12;

/// The gap the strip keeps above the player controls'
/// bottom bars (see the clearance functions below).
const double channelStripControlsGap = 8;

/// Whether the player shows the channel strip at all:
/// channel movement is offered (which already means
/// live viewing with at least two targets), the
/// standard variant is running (the TV variant keeps
/// its own channel movement, see the library comment),
/// and nothing else owns the picture — no standing
/// channel panel beside it, no PiP window, no
/// interruption banner over its bottom edge.
bool useChannelStrip({
  required bool canZap,
  required bool tvVariant,
  required bool listPanelShown,
  required bool inPictureInPicture,
  required bool interrupted,
}) =>
    canZap &&
    !tvVariant &&
    !listPanelShown &&
    !inPictureInPicture &&
    !interrupted;

/// The programme one card shows, under [mode]: the
/// title and span the card paints, all null when the
/// channel's answer carries nothing for the mode — no
/// programme resolved at all, or, for
/// [ChannelStripProgrammeMode.next], no following
/// programme in the guide. The card then keeps its
/// shape with the programme lines empty.
({String? title, DateTime? start, DateTime? end}) stripCardProgramme(
  PlayerLiveProgramme? programme,
  ChannelStripProgrammeMode mode,
) {
  if (programme == null) return (title: null, start: null, end: null);
  return switch (mode) {
    ChannelStripProgrammeMode.current => (
      title: programme.title,
      start: programme.start,
      end: programme.end,
    ),
    ChannelStripProgrammeMode.next =>
      programme.hasNext
          ? (
              title: programme.nextTitle,
              start: programme.nextStart,
              end: programme.nextEnd,
            )
          : (title: null, start: null, end: null),
  };
}

/// A card's time line (`04:00–04:30`), from the span
/// [stripCardProgramme] picked: empty when the span is
/// not there, so the line keeps its height without
/// inventing a time.
String stripCardTimeLabel(DateTime? start, DateTime? end) {
  if (start == null || end == null) return '';
  return '${formatTimeJst(start)}–${formatTimeJst(end)}';
}

/// The strip header's band label, from the watched
/// band's broadcasting type: the live list's own tab
/// wording （地デジ / BS / CS). An unrecognised band
/// carries no label — the header then names no band,
/// rather than inventing one.
String? channelStripBandLabel(int? broadcastingType) => switch (
  broadcastingType
) {
  terrestrialBroadcastingType => '地デジ',
  bsBroadcastingType => 'BS',
  csBroadcastingType => 'CS',
  _ => null,
};

/// Whether a resolved set of strip programmes has gone
/// stale and should be asked for again on the next
/// showing: nothing resolved yet, a resolution that
/// found no programme on any channel (a guide fetch
/// that failed answers so, and a later showing deserves
/// the retry), or a programme whose end has passed —
/// the guide has turned over since.
bool channelStripProgrammesStale(
  List<PlayerLiveProgramme?>? programmes,
  DateTime now,
) {
  if (programmes == null) return true;
  var anyProgramme = false;
  for (final programme in programmes) {
    if (programme == null) continue;
    anyProgramme = true;
    if (!programme.end.isAfter(now)) return true;
  }
  return programmes.isNotEmpty && !anyProgramme;
}

/// How far the strip's bottom edge stands above the
/// picture's bottom edge under the Material controls,
/// so the strip clears their bottom stack: the seek
/// bar's container and the bottom button bar share one
/// bottom-aligned stack (media_kit_video 2.0.1's
/// layout), the seek bar's container bottom resting
/// [seekBarMarginBottom] over the controls column's
/// padded bottom and the button bar likewise — the
/// strip clears whichever reaches higher, plus
/// [channelStripControlsGap]. The geometry is the one
/// the chapter ticks locate the seek bar line with
/// (see materialChapterSeekBarLine in
/// player_chapter_policy), read from the other end.
double materialChannelStripBottomClearance({
  required double columnPaddingBottom,
  required double seekBarMarginBottom,
  required double seekBarContainerHeight,
  required double bottomButtonBarMarginBottom,
  required double buttonBarHeight,
}) {
  final seekBarTop =
      columnPaddingBottom + seekBarMarginBottom + seekBarContainerHeight;
  final buttonBarTop =
      columnPaddingBottom + bottomButtonBarMarginBottom + buttonBarHeight;
  final higher = seekBarTop > buttonBarTop ? seekBarTop : buttonBarTop;
  return higher + channelStripControlsGap;
}

/// The same clearance under the desktop controls: their
/// seek bar container sits in the controls column
/// directly above the bottom button bar — whose total
/// extent in the column is [buttonBarExtent] —
/// translated down by [seekBarTranslate] over that bar,
/// so the strip clears the container's top edge, plus
/// [channelStripControlsGap]. The geometry is
/// desktopChapterSeekBarLine's (see
/// player_chapter_policy), read from the other end.
double desktopChannelStripBottomClearance({
  required double columnPaddingBottom,
  required double seekBarMarginBottom,
  required double seekBarContainerHeight,
  required double buttonBarExtent,
  required double seekBarTranslate,
}) {
  final containerBottom =
      columnPaddingBottom +
      buttonBarExtent -
      seekBarTranslate +
      seekBarMarginBottom;
  return containerBottom + seekBarContainerHeight + channelStripControlsGap;
}

/// The scroll offset that brings the card at [index]
/// to the strip's leading edge: each card ahead of it
/// takes its width and its gap in the content, and the
/// list's own leading padding cancels against the same
/// padding at the viewport's edge. Clamped to the
/// scrollable range, so the last channels stop at the
/// end instead of scrolling past it.
double channelStripScrollOffsetFor({
  required int index,
  required double maxScrollExtent,
}) {
  if (index <= 0 || maxScrollExtent <= 0) return 0;
  final target = index * (channelStripCardWidth + channelStripCardSpacing);
  return target > maxScrollExtent ? maxScrollExtent : target;
}
