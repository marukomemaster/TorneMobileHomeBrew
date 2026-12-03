/// Playback screen (Phase 5, plan 26): plays the decrypted TS
/// stream from the DTCP-IP session's loopback proxy via media_kit
/// (mpv). AVPlayer cannot decode MPEG-2 TS on iOS, hence media_kit.
///
/// Plan 29: the player's state streams are mirrored into the
/// playback diagnostics category (playing / buffering transitions
/// and mpv errors), mpv errors are surfaced on screen instead of
/// an eternal spinner, and a start watchdog turns "nothing ever
/// plays" into a classified timeout error.
///
/// Plan 30: mpv's network timeout is raised from its 5 s default
/// to 30 s before opening. In the build-8 field test the player
/// failed with "Failed to open" about 5 s after the content GET
/// while the (then packet-at-a-time) proxy had not delivered a
/// single byte yet; the proxy now streams and prefetches, and the
/// longer timeout keeps a slow path from tripping mpv first.
///
/// Plan 32: while the player reports playing, a wakelock keeps
/// the device from idle-sleeping (the build-10 iPad field test
/// had the device try to sleep about five minutes into playback).
/// The lock follows the playing stream exactly and is released
/// on pause, stop, error and when this screen is disposed.
///
/// Plan 35: the screen no longer owns a private controller — it
/// opens a session on the app-wide [PlaybackWakelock], so two
/// overlapping player screens cannot drop the OS lock from under
/// each other (build-13 field log).
///
/// Plan 39: live viewing reuses this screen unchanged. Nothing
/// here seeks, resumes, or assumes a stream length (recordings
/// also arrive as an unbounded chunked stream), so an endless
/// broadcast needs no special case; leaving the screen stops
/// the session in dispose, which is what a channel switch is.
/// The wakelock follows the playing stream exactly as it does
/// for recordings.
///
/// Plan 42: for live viewing, mpv's "Cannot seek in this
/// stream." complaint no longer fails the start. mpv queues an
/// initial seek for streams whose timestamps do not start at
/// zero (observed with DR broadcasts on Android) and reports
/// the refusal at error level even though playback itself is
/// unaffected; the live stream is unseekable by design, so the
/// complaint is logged and ignored (see player_error_policy).
/// Recorded playback keeps the previous behaviour.
///
/// Plan 53: subtitle (caption) and sub-audio controls. Every
/// stream kind carries its ARIB caption as a separate subtitle
/// track (measured; see player_track_policy), so the caption
/// toggle is mpv's subtitle track selection — and because mpv
/// may auto-select a caption track matching the device
/// language, the toggle's state is forced (sid=no before
/// open, re-applied when the track list settles) until the
/// user turns captions on. Dual-audio programmes carry a
/// second audio track; when two or more audio tracks exist an
/// audio switcher （主音声 / 副音声） is offered. The audio
/// selection lives only in this screen's state and nothing
/// is persisted — unlike the quality choice, which the
/// detail screens keep in the saved playback quality. The
/// caption toggle started out the same way, default-off on
/// every open; since the subtitle display settings (owner
/// request, 2026-12-02; see player_subtitle_policy.dart)
/// its *initial* state is the viewer's stored default,
/// snapshotted in [initState] like the other player
/// settings — toggling during playback still changes
/// nothing in the store.
///
/// Plan 54 corrections, driven by the owner's build-20 device
/// log and desktop-mpv measurements on the same streams:
/// (1) media_kit's synthetic 'auto'/'no' list entries are no
/// longer counted as tracks — plan 53's menu sent "副音声" on
/// a single-audio stream to aid=no (silence). Real tracks
/// only; see player_track_policy.
/// (2) mpv's demuxer cache stalls audio track switching on
/// unseekable streams indefinitely (measured: still no audio
/// decode 30 s after a switch; the same switch from a file
/// settles in ~0.15 s, and with cache=no in ~2 s), so the
/// player disables mpv's cache before open. Jitter buffering
/// is the proxy prefetch queue's job, not mpv's cache.
/// (3) The caption toggle's selection is correct, but the
/// bundled ffmpeg builds carry no ARIB caption decoder
/// (plan 54; see player_track_policy), so captions cannot
/// render until the libmpv builds gain one.
///
/// Plan 86: a recording can open at the resume position the
/// nasne holds for it ([PlayerScreen.initialStart]); the title
/// detail asks whether to continue from there or start over.
/// Before this the position was fetched and displayed but never
/// used, so every viewing of a long programme restarted at the
/// beginning (plan 85 item 1).
///
/// Plan 102: the other half of that pair — leaving this screen
/// reports where the viewing stopped ([PlayerScreen
/// .onResumePosition]), because the unit does not learn a
/// position from being streamed to: its points stayed zero
/// through every HB playback until this write existed, so
/// "continue" could never be offered for them. The terms of
/// the report (nothing when playback never started, zero —
/// a cleared point — when it ran to the end) are
/// player_resume_policy's.
///
/// Plan 104: leaving the screen could fail to stop the
/// audio. The plan-102 report ran first in dispose and read
/// the diagnostics log through ref; Riverpod 3 forbids ref
/// once the widget is deactivating, so the read threw a
/// StateError that aborted dispose before the player was
/// disposed and the session stopped — the screen went back
/// to the list and mpv kept playing (field report). Live
/// viewing escaped only because it has no report to send.
/// Dispose now decides the report from the state's own
/// fields, reads no provider (the log is captured in a
/// field at initState), and runs every teardown step —
/// player stop and dispose, session stop, the report last —
/// unconditionally through player_teardown_policy, each
/// guarded so one failure cannot starve the rest.
///
/// Plan 86 (plan 85 item 7): recorded playback gains a speed
/// control in the app bar (1.0 / 1.25 / 1.5 / 2.0, applied via
/// mpv's rate with pitch-corrected audio). Live viewing is
/// excluded — a live stream has nothing to catch up from
/// (see player_speed_policy).
///
/// Plan 86 (plan 85 item 9): the start-failure view leads
/// with a plain explanation and what to do next; the raw
/// player error moves into a collapsed detail section,
/// matching the playback error dialog (playback_launcher).
///
/// Plan 80: the seek-freeze fixes. Recorded playback now
/// runs with mpv's cache on (see player_cache_policy) so
/// the demuxer's re-reads stop round-tripping the proxy.
/// And a playback that had started and then dies mid-stream
/// — a fatal error after the start, or the silent stall of
/// plan 78, where mpv stopped on the last frame with no
/// error at all — is surfaced as an interruption over the
/// frozen frame, with a resume action that re-opens the
/// same session stream in place, instead of the screen
/// failing wholesale as if the start had been bad.
///
/// Player UI follow-up (after 1.4.0), from the owner's
/// device feedback: the recorded screen's transport row
/// gains ±10 s skip buttons, and the seek bar gains a
/// taller touch target. The buttons follow mpv's own
/// `seekable` property and stay disabled while the stream
/// is not seekable — with the loopback proxy's chunked,
/// range-less responses that is today's steady state (see
/// player_seek_policy). The seek bar's stock Material
/// theme leaves it flush with the bottom edge outside
/// fullscreen (zero margin, and the controls take no
/// safe-area padding there), under the iPhone home
/// indicator where a thumb cannot reach it; the themes
/// below raise its container height and thumb size and
/// lift the non-fullscreen bar off the edge.
///
/// The fixed lift alone did not clear the indicator on
/// the owner's devices (plan 105): the bottom margins
/// of the seek bar and of the bottom button bar sharing
/// its stack now grow by the device's actual bottom
/// view padding, so the whole touch target and the
/// button row sit above the gesture area, and the
/// interruption banner pads itself the same way (see
/// player_safe_area_policy).
///
/// Plan 112: chapter skip for recordings. The points
/// are the unit's own silence-cut chapters, fetched
/// once as the screen opens ([PlayerScreen.loadChapters])
/// and validated on the way in (see the core chapter
/// parsing) — a title whose data is absent or broken
/// simply has no chapter controls, and no interval
/// fallback stands in for them. The transport rows
/// gain previous / next chapter buttons beside the
/// ±10 s skips, following the same seekable signal,
/// and the seek bar gains a tick at each point: the
/// bar is media_kit's, built inside its controls with
/// no slot for markers, so the ticks are an overlay
/// aligned to the bar from the same theme values the
/// controls lay it out with (see player_chapter_policy
/// and _ChapterTicksOverlay). Live viewing has no
/// chapters and is untouched.
///
/// Plan 139: two Fire TV field failures, both on the player
/// side of an otherwise healthy stream. On Android at API 28
/// or below (Fire OS 7), media_kit's async initialization
/// can wait forever for an event reply, so the player is
/// created with the synchronous property path there (see
/// app/mpv_compat.dart). And the viewer's decode-mode
/// setting (see player_hwdec_policy.dart) can move MPEG-2 —
/// or all decoding — off a hardware path that never
/// produces a picture; it is applied before open, alongside
/// the cache mode.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' as services;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../app/bs_epg_providers.dart';
import '../app/cs_epg_providers.dart';
import '../app/mpv_compat.dart';
import '../app/picture_in_picture.dart';
import '../app/providers.dart';
import '../app/remote_cast_providers.dart';
import '../app/state.dart';
import '../app/variant.dart';
import '../core/core.dart';
import 'player_cache_policy.dart';
import 'player_channel_strip.dart';
import 'player_channel_strip_policy.dart';
import 'player_chapter_policy.dart';
import 'player_cm_autoskip_policy.dart';
import 'player_dialogue_policy.dart';
import 'player_error_policy.dart';
import 'player_hwdec_policy.dart';
import 'player_next_episode_policy.dart';
import 'player_portrait_panel.dart';
import 'player_portrait_policy.dart';
import 'player_volume_policy.dart';
import 'player_record_policy.dart';
import 'player_record_switch_policy.dart';
import 'player_resume_policy.dart';
import 'player_safe_area_policy.dart';
import 'player_seek_policy.dart';
import 'player_speed_policy.dart';
import 'player_subtitle_policy.dart';
import 'player_teardown_policy.dart';
import 'player_track_policy.dart';
import 'player_tv_controls.dart';
import 'player_tv_controls_policy.dart';
import 'player_zap_policy.dart';
import 'remote_cast_screen.dart';
import 'torne_style_policy.dart';
import 'widgets.dart';

/// A channel the viewer can move to from inside the
/// player (live viewing only): the name the header strip
/// shows, and the start that opens the channel's session —
/// the same start the channel's detail view runs for its
/// own viewing (see live_screen.dart). Switching channels
/// is starting the new channel's session after stopping
/// the old one (see PlaybackEngine.startLivePlayback).
class PlayerZapTarget {
  const PlayerZapTarget({
    required this.name,
    required this.start,
    this.broadcastingType,
    this.serviceId,
    this.networkId,
    this.transportStreamId,
    this.record,
    this.programmeState,
    this.stopProgramme,
    this.programme,
  });

  /// Display name: the channel's name, as the player's
  /// title for that channel.
  final String name;

  /// Starts this channel's playback session.
  final Future<PlaybackSession> Function() start;

  /// The channel's broadcast identity (user-fork
  /// addition, 2026-12-02): the programme-guide
  /// broadcasting type of the band the channel was
  /// listed under, and the channel's service id in
  /// it — what the standing channel panel matches the
  /// unit's channel lists and logo maps on to show the
  /// channel's number and logo beside its name (see
  /// [PlayerChannelPanel]). Null where the channel
  /// carried no broadcast identity: the panel then
  /// shows the name alone, in the same fixed-width
  /// column as its resolved neighbours.
  final int? broadcastingType;
  final int? serviceId;

  /// The rest of the channel's broadcast triple (user-fork
  /// addition, 2026-12-03): the network id and transport
  /// stream id beside [serviceId] — what remote playback's
  /// play-live command names the channel by, the identity
  /// the channel detail's TVで再生 sends (see
  /// remote_cast_screen.dart). Null on the same terms as
  /// [serviceId]: the channel carried no broadcast
  /// identity, and the portrait panel then offers no cast
  /// button while this channel is being watched.
  final int? networkId;
  final int? transportStreamId;

  /// Records the programme now on air on this channel
  /// (user-fork addition, 2026-11-26): the live side's
  /// reservation creation for the channel's current
  /// programme, run by the player's record button and
  /// the channel list menu's record item, and answering
  /// what the attempt came to (see player_record_policy).
  /// Null where the channel's programme cannot be
  /// resolved to a reservation — a band the programme
  /// guide does not carry, or a channel without broadcast
  /// identity: the player then offers no record action
  /// while this channel is being watched.
  ///
  /// [programmeState] and [stopProgramme] come with this
  /// one as a set: all three are the channel's programme
  /// actions, or the channel carries none of them.
  final Future<LiveRecordResult> Function()? record;

  /// The reservation state of the programme now on air
  /// on this channel (user-fork addition, 2026-11-26):
  /// answered by the live side from the reservation
  /// list, and asked by the player when this channel
  /// becomes the watched one and after each record /
  /// stop, so the record controls can offer stopping a
  /// recording in progress — or cancelling a reservation
  /// — instead of recording (see player_record_policy).
  final Future<LiveProgrammeReservationState> Function()? programmeState;

  /// Stops the recording of, or cancels the reservation
  /// for, the programme now on air on this channel
  /// (user-fork addition, 2026-11-26): the live side
  /// deletes the programme's reservation through the
  /// reservation list's own delete path, after the
  /// player's confirmation, and answers what the attempt
  /// came to (see player_record_policy).
  final Future<LiveRecordStopResult> Function()? stopProgramme;

  /// The programme now on air on this channel, with
  /// the one that follows it (user-fork addition,
  /// 2026-12-03): resolved by the live side in the
  /// programme guide, the record action's own way, and
  /// read by the portrait live layout for its programme
  /// block and detail section (see
  /// player_portrait_policy). Null where the channel
  /// cannot be resolved in the guide — it carries no
  /// broadcast identity, or its band has no guide side:
  /// the panel then shows the channel alone. Display
  /// only; nothing about a reservation runs through it.
  final Future<PlayerLiveProgramme?> Function()? programme;
}

/// A recording the viewer can move to from inside the
/// player (recordings only; user-fork addition,
/// 2026-11-26): the title's name, the start that opens
/// its session — the same start the title's detail view
/// runs for its own playback (see titles_screen.dart) —
/// and the per-title playback terms a switch adopts when
/// it lands: where the title opens, where its stopping
/// position is reported, and where its chapter points
/// come from. Switching recordings is starting the new
/// title's session after stopping the old one, the same
/// shape as a channel zap.
class PlayerRecordTarget {
  const PlayerRecordTarget({
    required this.name,
    required this.start,
    this.initialStart,
    this.onResumePosition,
    this.loadChapters,
    this.broadcastStart,
  });

  /// Display name: the recording's title, as the player's
  /// title while it plays.
  final String name;

  /// The broadcast start the unit recorded for this
  /// title (its scheduled start), or null when the
  /// listing carries none. Read by the next-episode
  /// auto-play (see player_next_episode_policy) as the
  /// date-ordering evidence; nothing else consumes it.
  final DateTime? broadcastStart;

  /// Starts this recording's playback session.
  final Future<PlaybackSession> Function() start;

  /// Where this recording opens when a switch lands on
  /// it (see [PlayerScreen.initialStart]); null starts
  /// at the beginning.
  final Duration? initialStart;

  /// Where this recording's stopping position goes when
  /// the viewer leaves it — by closing the screen or by
  /// switching to another recording (see
  /// [PlayerScreen.onResumePosition]).
  final Future<void> Function(Duration position)? onResumePosition;

  /// Where this recording's chapter points come from
  /// (see [PlayerScreen.loadChapters]).
  final Future<List<Duration>> Function()? loadChapters;
}

/// One zap target's resolved panel display: the
/// channel number and logo bytes its row leads with,
/// either of which may be missing (see
/// [PlayerChannelPanel]).
typedef PlayerChannelDisplay = ({int? channelNumber, List<int>? logoBytes});

/// The standing channel list of the live player (see
/// [PlayerScreen.zapTargets]): the band's channels in
/// a list kept at hand while zapping around — the
/// right-click / long-press menu is a glance, this is
/// the list. It stays live on the start error, like
/// the menu, so a channel whose start failed can be
/// left from here too.
///
/// Each row leads with the channel's logo over its
/// number, resolved from the unit's channel lists and
/// logo maps the live list's way (see
/// _LiveList._resolveChannelDisplay in
/// live_screen.dart): a target is matched to its
/// band's channel list on the service id it carries,
/// and the number shown is that entry's own
/// channelNumber, in the official three digits. The
/// panel carries no torne-style gate — the logo and
/// the number are channel identification, not
/// decoration, so they show on every platform the
/// panel does (owner request 2026-12-02, from the
/// Windows two-pane viewing). A channel that resolves
/// to no logo shows its number alone, and one that
/// resolves to neither keeps just its name — in the
/// same fixed-width column, so every row's name starts
/// at the same edge and every row keeps its height.
/// The current channel keeps the tile's selection and
/// a check beside its number, the mark the classic
/// icon leading carried. Without a unit to resolve
/// against ([reg] null) the rows keep that classic
/// icon leading instead.
class PlayerChannelPanel extends ConsumerWidget {
  const PlayerChannelPanel({
    super.key,
    required this.reg,
    required this.targets,
    required this.currentIndex,
    required this.enabled,
    required this.onSelect,
  });

  /// The unit the targets belong to; null keeps the
  /// classic icon rows (see the class doc).
  final RegisteredNasne? reg;

  /// The channels, in the order the live list shows
  /// them.
  final List<PlayerZapTarget> targets;

  /// The channel being watched: its row is selected
  /// and carries the check.
  final int currentIndex;

  /// Whether a tap moves the viewing (false while a
  /// zap is in flight, the state the screen holds).
  final bool enabled;

  /// Moves the viewing to the tapped channel.
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unit = reg;
    final displays = unit == null
        ? const <PlayerChannelDisplay>[]
        : _resolveDisplays(ref, unit);
    return ListView.builder(
      itemCount: targets.length,
      itemBuilder: (context, i) {
        final current = i == currentIndex;
        return ListTile(
          selected: current,
          leading: unit == null
              ? Icon(current ? Icons.check : Icons.live_tv_outlined)
              : _panelLeading(context, displays[i], current),
          title: Text(
            targets[i].name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: enabled ? () => onSelect(i) : null,
        );
      },
    );
  }

  /// Resolves each target's number and logo from the
  /// unit's channel lists and logo maps, the live
  /// list's way: matched on the service id the target
  /// carries, the number the channel list's own entry
  /// carries. A band's lists and logos are only
  /// watched when a target of the band is actually
  /// listed. A target with no broadcast identity, or
  /// one the loaded lists do not carry, resolves to
  /// an empty display — its row keeps just its name,
  /// in the same fixed-width column.
  List<PlayerChannelDisplay> _resolveDisplays(
    WidgetRef ref,
    RegisteredNasne reg,
  ) {
    bool hasBand(int type) => targets.any((t) => t.broadcastingType == type);
    final lists = <int, List<Channel>>{};
    final logoMaps = <int, Map<int, List<int>>>{};
    if (hasBand(terrestrialBroadcastingType)) {
      lists[terrestrialBroadcastingType] =
          ref.watch(channelsProvider(reg)).value ?? const <Channel>[];
      logoMaps[terrestrialBroadcastingType] =
          ref.watch(channelLogosProvider(reg)).value ??
          const <int, List<int>>{};
    }
    if (hasBand(bsBroadcastingType)) {
      lists[bsBroadcastingType] =
          ref.watch(bsChannelsProvider(reg)).value ?? const <Channel>[];
      logoMaps[bsBroadcastingType] =
          ref.watch(bsChannelLogosProvider(reg)).value ??
          const <int, List<int>>{};
    }
    if (hasBand(csBroadcastingType)) {
      lists[csBroadcastingType] =
          ref.watch(csChannelsProvider(reg)).value ?? const <Channel>[];
      logoMaps[csBroadcastingType] =
          ref.watch(csChannelLogosProvider(reg)).value ??
          const <int, List<int>>{};
    }
    return [
      for (final target in targets) _displayFor(target, lists, logoMaps),
    ];
  }

  /// One target's display out of the loaded [lists]
  /// and [logoMaps] (see [_resolveDisplays]).
  PlayerChannelDisplay _displayFor(
    PlayerZapTarget target,
    Map<int, List<Channel>> lists,
    Map<int, Map<int, List<int>>> logoMaps,
  ) {
    final type = target.broadcastingType;
    final serviceId = target.serviceId;
    if (type == null || serviceId == null) {
      return (channelNumber: null, logoBytes: null);
    }
    Channel? match;
    for (final c in lists[type] ?? const <Channel>[]) {
      if (c.serviceId == serviceId) {
        match = c;
        break;
      }
    }
    return (
      channelNumber: match?.channelNumber,
      logoBytes: logoMaps[type]?[serviceId],
    );
  }

  /// The row's leading under a unit (owner request
  /// 2026-12-02): the station logo over the channel
  /// number, in a column of one fixed width — the
  /// live list's torne leading's shape — so the rows'
  /// names start at the same edge whether the channel
  /// provides a logo, only a number, or neither. The
  /// logo slot keeps its height when no logo paints,
  /// and the number line keeps its height when no
  /// number resolved (an empty label in the same
  /// style), for the same reason. The current
  /// channel's check sits at the number line's left,
  /// the mark the classic icon leading carried.
  Widget _panelLeading(
    BuildContext context,
    PlayerChannelDisplay display,
    bool current,
  ) {
    final theme = Theme.of(context);
    final numberStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );
    return SizedBox(
      width: 56,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 24,
            child: display.logoBytes == null
                ? null
                : Image.memory(
                    Uint8List.fromList(display.logoBytes!),
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.high,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
          ),
          SizedBox(
            height: 24,
            child: Stack(
              children: [
                Center(
                  child: Text(
                    display.channelNumber == null
                        ? ''
                        : torneChannelNumberText(display.channelNumber!),
                    style: numberStyle,
                  ),
                ),
                if (current)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Icon(Icons.check, size: 14),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.title,
    required this.session,
    this.live = false,
    this.initialStart,
    this.onResumePosition,
    this.loadChapters,
    this.zapTargets,
    this.zapIndex = 0,
    this.zapReg,
    this.liveProgramme,
    this.recordTargets,
    this.recordIndex = 0,
  });

  /// Display heading: a recording's title, or a live channel's
  /// name (plan 39). The screen itself is source-agnostic — it
  /// plays the session's stream, finite or endless.
  final String title;
  final PlaybackSession session;

  /// Whether the session is a live broadcast (plan 43). A live
  /// stream is unseekable by design, so mpv's seek complaint is
  /// non-fatal there (see player_error_policy).
  final bool live;

  /// Where a recording starts playing (plan 86): the resume
  /// position the nasne recorded for the title, when the viewer
  /// chose to continue from it. Null (and always null for live)
  /// starts at the beginning. Handed to mpv as the open start,
  /// so the proxy's time-seek path establishes the stream at
  /// that position from the first byte.
  final Duration? initialStart;

  /// Where the position a recording was stopped at goes when
  /// this screen closes (plan 102): the unit is told, so its
  /// resume point — the value [initialStart] is later read
  /// from — follows the viewer. What is sent follows
  /// player_resume_policy: the stopped-at position, or zero
  /// (clearing the point) when playback ran to the end, and
  /// nothing at all when playback never started. Null (live
  /// viewing has no position to report) disables the report.
  ///
  /// The report is a notification to the unit, not local
  /// persistence: it is awaited inside its own task off the
  /// dispose path, and a failure is logged to the playback
  /// diagnostics and dropped — leaving the player must never
  /// fail or hang because a report did not land.
  ///
  /// Plan 104: the report is decided from the screen's own
  /// fields before teardown and sent as a guarded teardown
  /// step once the player's stop is under way; see
  /// player_teardown_policy for why dispose touches no ref
  /// and lets no step's failure starve the rest.
  final Future<void> Function(Duration position)? onResumePosition;

  /// Where this recording's chapter points come from
  /// (plan 112): called once as the screen opens and
  /// expected to answer the title's validated points.
  /// An empty answer — no chapters, or data that failed
  /// validation — simply leaves the screen without
  /// chapter controls. Null (live viewing has no
  /// chapters) disables the feature. The load runs
  /// beside the open, never before it, and a failure is
  /// logged and dropped: chapters decorate playback and
  /// must not delay or fail it.
  final Future<List<Duration>> Function()? loadChapters;

  /// The channels the viewer can move between without
  /// leaving the player (live viewing only, owner request
  /// 2026-11-23): the band's playable channels in the order
  /// the live list shows them, with the channel this screen
  /// opened at [zapIndex]. The header shows the previous
  /// and next channels beside the current one, and the
  /// up / down keys move as well (see player_zap_policy).
  /// Null — recordings, and live viewing whose band has a
  /// single playable channel — keeps the plain title and
  /// offers no movement.
  final List<PlayerZapTarget>? zapTargets;

  /// Where [zapTargets] starts: the index of the channel
  /// [session] is playing.
  final int zapIndex;

  /// The unit [zapTargets] belong to (user-fork
  /// addition, 2026-12-02): the standing channel panel
  /// resolves each target's logo and number against
  /// this unit's channel lists and logo maps, the live
  /// list's way (see [PlayerChannelPanel]). Null — a
  /// player built without the unit at hand — keeps the
  /// panel's classic icon rows.
  final RegisteredNasne? zapReg;

  /// Where the portrait live layout's programme comes
  /// from when the viewing carries no zap targets
  /// (user-fork addition, 2026-12-03): the opened
  /// channel's on-air programme, resolved by the live
  /// side like a zap target's own (see
  /// [PlayerZapTarget.programme]). With zap targets the
  /// targets' callbacks serve instead, so the programme
  /// follows a channel switch.
  final Future<PlayerLiveProgramme?> Function()? liveProgramme;

  /// The recordings the viewer can move between without
  /// leaving the player (recordings only; user-fork
  /// addition, 2026-11-26): the playable titles of the
  /// recorded list, in the order the list shows them,
  /// with the title this screen opened at [recordIndex].
  /// The standing list panel (the same layout as the
  /// live channel panel) offers them, and picking one
  /// switches playback in place. Null — live viewing,
  /// and a recorded list with a single playable title —
  /// offers no movement.
  final List<PlayerRecordTarget>? recordTargets;

  /// Where [recordTargets] starts: the index of the
  /// title [session] is playing.
  final int recordIndex;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  late final Player _player;
  late final VideoController _videoController;
  late final WakelockSession _wakelockSession;

  /// Whether this screen's player runs media_kit's
  /// synchronous property path (plan 139): Android at API 28
  /// or below, decided once in [initState] from the SDK int
  /// read at startup (see app/mpv_compat.dart).
  bool _legacySyncMpvInit = false;

  /// The viewer's video decode mode in force for this screen
  /// (plan 139; see player_hwdec_policy.dart), snapshotted in
  /// [initState] so the video controller and the properties
  /// [_open] sets cannot disagree. A settings change applies
  /// from the next playback, like the buffer choice.
  late final VideoHwdecMode _hwdecMode;

  /// Whether this screen runs on the TV variant, snapshotted
  /// in [initState] (the variant is chosen once at startup).
  /// The TV variant replaces the stock video controls with
  /// the remote-driven ones (plan 147; see
  /// player_tv_controls.dart) — the stock Material controls
  /// answer pointer events only, so a remote can neither
  /// raise them nor focus their buttons.
  late final bool _tvVariant;

  /// Whether the platform offers picture-in-picture to
  /// this screen (user-fork addition, 2026-12-03): asked
  /// of the PiP bridge once at open on the standard
  /// Android edition and handed to the portrait panel,
  /// whose PinP button stands only while this is true.
  /// The TV variant and every other platform never ask
  /// and keep it false (see app/picture_in_picture.dart).
  bool _pipSupported = false;

  /// Whether this screen has already asked for the TV
  /// variant's automatic fullscreen entry (owner request
  /// 2026-11-28; see _tvControls): asked once, so a viewer
  /// who leaves fullscreen by hand stays out.
  bool _autoFullscreenRequested = false;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Timer? _watchdog;

  /// A touch long press on the viewing area, tracked
  /// from the observing pointer listener (see
  /// _onPlayerPointerDown): while the timer runs, the
  /// press is still down and still; when it fires, the
  /// channel list opens at the press position.
  Timer? _zapLongPressTimer;
  int? _zapLongPressPointer;
  Offset? _zapLongPressStart;
  bool _playing = false;
  String? _error;

  /// Interruption state (plan 80): playback that had started
  /// stopped mid-stream — a fatal player error after the
  /// start, or the silent stall of plan 78 — and the notice
  /// with its resume action is showing over the frozen frame.
  bool _interrupted = false;
  String? _interruptDetail;
  Timer? _stallTimer;

  /// The latest value of the playing stream (unlike
  /// [_playing], which latches once playback has started),
  /// and the signals the interruption policy reads: mpv's
  /// end-of-stream flag, whether buffering was the last
  /// observed state while playing, and the last position a
  /// resume should return to.
  bool _playingNow = false;
  bool _completed = false;
  bool _bufferingSincePlaying = false;
  Duration _lastPosition = Duration.zero;

  /// How long a mid-stream stop may last before it is
  /// surfaced as an interruption (plan 80): long enough for
  /// mpv's own recovery and a passing stall, short enough
  /// that a dead playback does not sit silent.
  static const Duration stallTimeout = Duration(seconds: 10);

  /// Tracks the demuxer currently reports, and the selection
  /// mpv currently holds (plan 53). Both start empty/'auto'
  /// and settle once the stream is being demuxed.
  Tracks _tracks = const Tracks();
  Track _selectedTrack = const Track();

  /// The demuxer's real audio tracks, without media_kit's
  /// synthetic 'auto'/'no' entries (plan 54).
  List<AudioTrack> get _realAudioTracks => [
    for (final track in _tracks.audio)
      if (isRealTrackId(track.id)) track,
  ];

  /// The demuxer's real subtitle tracks (plan 54).
  List<SubtitleTrack> get _realSubtitleTracks => [
    for (final track in _tracks.subtitle)
      if (isRealTrackId(track.id)) track,
  ];

  /// The caption toggle (plan 53). Its initial state is
  /// the stored subtitle default ([_subtitleSettings],
  /// snapshotted in [initState]); toggling here changes
  /// this state only and is never written back.
  bool _subtitlesOn = false;

  /// The playback rate (plan 86, plan 85 item 7): 1.0 is
  /// normal speed. Offered for recordings only (see
  /// player_speed_policy); kept in this state only, like the
  /// caption and audio selections, and never persisted. mpv
  /// holds the rate on the player instance, so it carries
  /// over the in-place resume's re-open (plan 80) unchanged.
  double _playbackRate = 1.0;

  /// Whether mpv reports the current stream seekable,
  /// observed from its `seekable` property (player UI
  /// follow-up). Starts false — the skip buttons stay
  /// disabled until mpv gives a definite yes — and follows
  /// the property for the screen's lifetime. The buttons
  /// listen to this notifier directly, so no rebuild of
  /// this screen is involved when it flips. The property
  /// observation is registered on the player instance and
  /// dies with it; the notifier itself holds nothing that
  /// needs releasing.
  final ValueNotifier<bool> _seekable = ValueNotifier<bool>(false);

  /// The recording's chapter points (plan 112), loaded
  /// once as the screen opens (see [_loadChapters]).
  /// Empty — live viewing, a title without chapters, a
  /// load that failed — keeps the chapter buttons out
  /// of the transport rows and the ticks off the seek
  /// bar.
  List<Duration> _chapters = const [];

  /// Whether CM auto skip is on for this playback
  /// (user-fork addition): a snapshot of
  /// cmAutoSkipProvider taken in [initState], the same
  /// snapshot rule as the other player settings, so a
  /// change in Settings applies from the next playback.
  bool _cmAutoSkipEnabled = false;

  /// The viewer's subtitle display settings (owner
  /// request, 2026-12-02): a snapshot of
  /// subtitleSettingsProvider taken in [initState], the
  /// same snapshot rule as the other player settings.
  /// Its default-on seeds [_subtitlesOn]; its style is
  /// pinned before open in [_open] (see
  /// player_subtitle_policy.dart).
  SubtitleSettings _subtitleSettings = const SubtitleSettings();

  /// The start of the CM run the viewer seeked into by
  /// hand during this playback: auto skip leaves that
  /// run alone (see player_cm_autoskip_policy). Set
  /// from the position stream when a jump that is not
  /// an auto skip seek lands inside a run.
  Duration? _cmSuppressedRunStart;

  /// The target of an auto skip seek still in flight:
  /// position reports behind it must not retrigger the
  /// same skip, and its landing must not read as a
  /// manual seek. Cleared when the position reaches it
  /// or the seek fails.
  Duration? _cmAutoSkipPendingTarget;

  /// Whether next-episode auto-play is on for this
  /// screen (user-fork addition): a snapshot of
  /// nextEpisodeAutoPlayProvider taken in [initState],
  /// the same snapshot rule as the CM auto skip, so a
  /// change in Settings applies from the next playback.
  bool _nextEpisodeAutoPlayEnabled = false;

  /// Whether the next-episode card is currently shown
  /// over the picture: driven by the position reports
  /// through player_next_episode_policy, and flipped
  /// only on a change so the position stream does not
  /// rebuild the screen on every report.
  bool _nextEpisodeCardShown = false;

  /// Whether the viewer dismissed the next-episode
  /// card for the title now playing: dismissing the
  /// card dismisses this title's auto-play with it
  /// (the card is the auto-play's notice). Per title —
  /// a switch to another recording resets it, like the
  /// CM auto skip's per-title state.
  bool _nextEpisodeDismissed = false;

  /// Whether the completion of the title now playing
  /// has already been answered with an auto-play
  /// switch: the completion signal can repeat, and a
  /// title is switched away from at most once by it.
  /// Per title, reset on a switch like the rest.
  bool _nextEpisodeAutoPlayFired = false;

  /// How long playback may take to reach the playing state before
  /// the screen gives up with a timeout error (plan 29). Kept
  /// above mpv's network timeout (plan 30) so mpv's own classified
  /// error normally surfaces first and this stays a backstop.
  static const Duration startTimeout = Duration(seconds: 45);

  /// mpv's network timeout, set before opening (plan 30). The
  /// factory default of 5 s is shorter than a slow path's time to
  /// first byte even with the streaming proxy.
  static const int mpvNetworkTimeoutSeconds = 30;

  /// Seek bar dimensions in the video controls (player UI
  /// follow-up). The stock Material theme's visible bar is
  /// 2.4 px inside a 36 px container with a 12.8 px thumb;
  /// the container is the touch target, so it grows to
  /// 48 px, the thumb to 16 px and the visible bar to 4 px.
  /// The desktop theme takes the same three values.
  static const double seekBarThickness = 4.0;
  static const double seekBarTouchHeight = 48.0;
  static const double seekBarThumbDiameter = 16.0;

  /// How far the non-fullscreen seek bar is lifted off the
  /// video's bottom edge (player UI follow-up). Outside
  /// fullscreen the stock theme gives the bar a zero margin
  /// and the controls no safe-area padding, leaving it
  /// under the iPhone home indicator; the fullscreen theme
  /// already carries a 42 px margin over the safe-area
  /// padding and keeps it. This lift is only the gap kept
  /// above the gesture area: the theme adds the device's
  /// bottom view padding under it (plan 105, see
  /// player_safe_area_policy).
  static const double seekBarBottomLift = 12.0;

  /// The diagnostics log, captured in [initState] (plan
  /// 104): dispose and the teardown it drives read no
  /// provider through ref — Riverpod 3 throws once the
  /// widget is deactivating, and a throw there aborts the
  /// teardown (see player_teardown_policy).
  late final DiagLog _diag;

  /// The session currently playing: [PlayerScreen.session]
  /// at the first open, and the zap target's own session
  /// after a channel switch (see _zapTo). Leaving the
  /// screen stops this one; a switch stops the replaced
  /// one as it swaps.
  late PlaybackSession _session;

  /// The per-title playback terms in force: the widget's
  /// [PlayerScreen.initialStart], [PlayerScreen.onResumePosition]
  /// and [PlayerScreen.loadChapters] at the first open,
  /// and the record target's own after a switch to another
  /// recording (see _switchToRecord). [_open] and the
  /// resume report read these, never the widget's, so a
  /// switch cannot open the new title on the old one's
  /// terms or report the old title's stopping position
  /// against the new one's name.
  Duration? _initialStart;
  Future<void> Function(Duration position)? _resumeSink;
  Future<List<Duration>> Function()? _chapterLoader;

  /// Where the viewer stands in [PlayerScreen.zapTargets].
  int _zapIndex = 0;

  /// Where the viewer stands in
  /// [PlayerScreen.recordTargets].
  int _recordIndex = 0;

  /// Whether the standing list panel (the channel list
  /// at live viewing, the recorded list at a recording)
  /// is shown beside (or below) the viewing area
  /// (user-fork addition, 2026-11-26; see _bodyWithPanel).
  /// Off at open: the plain full-bleed picture stays
  /// the default, and the viewer summons the list.
  bool _listPanelVisible = false;

  /// A switch is in flight (a channel zap, or a move to
  /// another recording): the old session is stopping or
  /// the new one is starting. Movement input is ignored
  /// meanwhile, so a held key or a double tap cannot
  /// queue competing starts against one tuner.
  bool _zapping = false;

  /// An open is in flight (the first open, or a switch's):
  /// channel movement and the in-place resume wait for it
  /// to land, so two opens never race on the one player.
  bool _opening = false;

  /// A record or stop request is in flight (the live
  /// side is creating or deleting the reservation for
  /// the programme being watched): the record controls
  /// hold off meanwhile, so a second press cannot race a
  /// duplicate create or delete against the unit.
  bool _recordBusy = false;

  /// The reservation state of the programme being
  /// watched, as the current channel's state query last
  /// reported it (see [PlayerZapTarget.programmeState]):
  /// decides whether the record controls offer recording
  /// the programme, stopping its recording, or cancelling
  /// its reservation. Asked when the screen opens, when
  /// a channel switch lands, and after each record /
  /// stop (see _refreshProgrammeState).
  LiveProgrammeReservationState _programmeState =
      LiveProgrammeReservationState.none;

  /// The ticket of the newest programme-state query: a
  /// query that lands after a newer one started — the
  /// viewer zapped on, or an action refreshed the state —
  /// must not overwrite the state of the programme now
  /// being watched.
  int _programmeStateTicket = 0;

  /// The programme now on air on the channel being
  /// watched, as the current channel's programme query
  /// last reported it (user-fork addition, 2026-12-03):
  /// the portrait live layout's programme block and
  /// detail section render from it. Asked when the
  /// screen opens, when a channel switch lands, and
  /// again when the standing programme's end passes
  /// (see _refreshLiveProgramme).
  PlayerLiveProgramme? _liveProgramme;

  /// The ticket of the newest programme query: the
  /// guard [_programmeStateTicket] keeps, for the same
  /// reason — a late answer must not overwrite the
  /// programme of the channel now being watched.
  int _liveProgrammeTicket = 0;

  /// Fires when the watched programme's end passes, so
  /// its successor takes the portrait panel over without
  /// the viewer touching anything. Cancelled on a
  /// channel switch and on leaving.
  Timer? _liveProgrammeTimer;

  /// The video's state key (user-fork addition,
  /// 2026-12-03): the portrait panel's fullscreen button
  /// enters the video's own fullscreen through it, the
  /// same fullscreen the controls' button enters from
  /// inside.
  final _videoStateKey = GlobalKey<VideoState>();

  /// Whether channel movement is offered (see
  /// player_zap_policy).
  bool get _canZap =>
      canZap(live: widget.live, targetCount: widget.zapTargets?.length ?? 0);

  /// Whether movement between recordings is offered
  /// (see player_record_switch_policy).
  bool get _canSwitchRecords => canSwitchRecords(
    live: widget.live,
    targetCount: widget.recordTargets?.length ?? 0,
  );

  /// The record targets as the next-episode decision
  /// sees them (see player_next_episode_policy): each
  /// target's title and broadcast start, in the list's
  /// order. Empty when this viewing carries no record
  /// targets (live viewing, a lone title).
  List<EpisodeCandidate> get _episodeCandidates {
    final targets = widget.recordTargets;
    if (targets == null) return const [];
    return [
      for (final target in targets)
        (title: target.name, broadcastStart: target.broadcastStart),
    ];
  }

  /// The index of the next episode after the recording
  /// now playing, or null when there is none — the
  /// policy's answer over [_episodeCandidates] at the
  /// standing record index. Read fresh at each use:
  /// the answer follows a switch on its own, because
  /// the index it reads has moved.
  int? get _nextEpisodeIndex {
    if (!_canSwitchRecords) return null;
    return nextEpisodeIndex(
      candidates: _episodeCandidates,
      currentIndex: _recordIndex,
    );
  }

  /// The record action of the channel being watched, or
  /// null when this viewing carries none: recordings,
  /// and live channels whose zap target has none (see
  /// [PlayerZapTarget.record]). Read from the zap index
  /// as it stands, so the action follows a channel
  /// switch to the new channel's programme.
  Future<LiveRecordResult> Function()? get _currentRecordAction {
    final targets = widget.zapTargets;
    if (targets == null || _zapIndex < 0 || _zapIndex >= targets.length) {
      return null;
    }
    return targets[_zapIndex].record;
  }

  /// The programme-state query of the channel being
  /// watched (see [PlayerZapTarget.programmeState]),
  /// read from the zap index as it stands, like the
  /// record action beside it.
  Future<LiveProgrammeReservationState> Function()? get _currentStateQuery {
    final targets = widget.zapTargets;
    if (targets == null || _zapIndex < 0 || _zapIndex >= targets.length) {
      return null;
    }
    return targets[_zapIndex].programmeState;
  }

  /// The programme query of the channel being watched
  /// (see [PlayerZapTarget.programme]), read from the
  /// zap index as it stands, like the record action
  /// beside it. Without zap targets, the screen's own
  /// query for the opened channel serves (see
  /// [PlayerScreen.liveProgramme]).
  Future<PlayerLiveProgramme?> Function()? get _currentProgrammeQuery {
    final targets = widget.zapTargets;
    if (targets == null) return widget.liveProgramme;
    if (_zapIndex < 0 || _zapIndex >= targets.length) return null;
    return targets[_zapIndex].programme;
  }

  /// The stop action of the channel being watched (see
  /// [PlayerZapTarget.stopProgramme]), read from the zap
  /// index as it stands, like the record action.
  Future<LiveRecordStopResult> Function()? get _currentStopAction {
    final targets = widget.zapTargets;
    if (targets == null || _zapIndex < 0 || _zapIndex >= targets.length) {
      return null;
    }
    return targets[_zapIndex].stopProgramme;
  }

  /// Whether this viewing offers the record action at
  /// all (its presence in the controls and the channel
  /// list menu): live viewing on a channel that carries
  /// one. Presence does not follow the in-flight flags,
  /// so the controls' layout stays put across a switch;
  /// [_canRecord] decides whether a press runs.
  bool get _recordOffered => widget.live && _currentRecordAction != null;

  /// Whether a record press runs now (see
  /// player_record_policy): the offered action, with no
  /// record, channel switch or open in flight.
  bool get _canRecord => canRecordCurrentProgramme(
    live: widget.live,
    hasRecordAction: _currentRecordAction != null,
    busy: _recordBusy || _zapping || _opening,
  );

  /// Whether a stop press runs now (see
  /// player_record_policy): the offered action, a state
  /// with something to stop, and nothing in flight.
  bool get _canStop => canStopCurrentProgramme(
    live: widget.live,
    hasStopAction: _currentStopAction != null,
    state: _programmeState,
    busy: _recordBusy || _zapping || _opening,
  );

  /// Whether the record controls' press runs now: the
  /// record gate while the programme has no reservation,
  /// the stop gate while it has one.
  bool get _canActOnProgramme =>
      _programmeState == LiveProgrammeReservationState.none
      ? _canRecord
      : _canStop;

  /// The heading while no zap header is shown: the
  /// record target the viewer stands on, so the title
  /// follows a switch; the widget's own title otherwise
  /// (and for live viewing, which the zap header covers
  /// whenever targets exist).
  String get _displayTitle {
    final targets = widget.recordTargets;
    if (targets != null && targets.isNotEmpty) {
      return targets[_recordIndex].name;
    }
    return widget.title;
  }

  @override
  void initState() {
    super.initState();
    _diag = ref.read(diagLogProvider);
    _tvVariant = ref.read(appVariantProvider).isTv;
    if (Platform.isAndroid && !_tvVariant) {
      unawaited(_resolvePipSupport());
    }
    _session = widget.session;
    _initialStart = widget.initialStart;
    _resumeSink = widget.onResumePosition;
    _chapterLoader = widget.loadChapters;
    _zapIndex = widget.zapIndex;
    final zapTargets = widget.zapTargets;
    if (zapTargets != null &&
        (_zapIndex < 0 || _zapIndex >= zapTargets.length)) {
      // A caller-supplied index outside the targets must
      // not reach the header's lookups; fall back to the
      // first target rather than failing the screen.
      _zapIndex = 0;
    }
    _recordIndex = widget.recordIndex;
    final recordTargets = widget.recordTargets;
    if (recordTargets != null &&
        (_recordIndex < 0 || _recordIndex >= recordTargets.length)) {
      // The same guard as the zap index: a caller-supplied
      // index outside the targets falls back to the first
      // target rather than failing the screen.
      _recordIndex = 0;
    }
    if (_canZap) {
      services.HardwareKeyboard.instance.addHandler(_onZapKeyEvent);
    }
    // The player's mpv initialization follows the device's
    // Android generation (plan 139; see app/mpv_compat.dart):
    // at API 28 or below the async initialization can wait
    // forever for an event reply, so the player is created
    // with the synchronous property path there. The SDK int
    // was read at startup (app/android_sdk.dart); an unknown
    // value keeps the long-standing async default.
    final androidSdkInt = ref.read(androidSdkIntProvider);
    _legacySyncMpvInit = shouldUseLegacySyncMpvInit(
      isAndroid: Platform.isAndroid,
      androidSdkInt: androidSdkInt,
    );
    _player = _legacySyncMpvInit
        ? Player(configuration: const PlayerConfiguration(async: false))
        : Player();
    if (_legacySyncMpvInit) {
      _diag(
        DiagCategory.playback,
        'player: legacy sync mpv init (async: false, android api '
        '$androidSdkInt)',
      );
      unawaited(_kickLegacyMpvAfterInit());
    }
    _hwdecMode = ref.read(videoHwdecModeProvider);
    _cmAutoSkipEnabled = ref.read(cmAutoSkipProvider);
    _nextEpisodeAutoPlayEnabled = ref.read(nextEpisodeAutoPlayProvider);
    _subtitleSettings = ref.read(subtitleSettingsProvider);
    _subtitlesOn = _subtitleSettings.defaultOn;
    _videoController = videoControllerHardwareAcceleration(_hwdecMode)
        ? VideoController(_player)
        : VideoController(
            _player,
            configuration: const VideoControllerConfiguration(
              enableHardwareAcceleration: false,
            ),
          );
    _wakelockSession = ref.read(playbackWakelockProvider).openSession();
    _watchdog = Timer(startTimeout, _onStartTimeout);
    _subscriptions.add(
      _player.stream.playing.listen((playing) {
        _diag(DiagCategory.playback, 'player: playing=$playing');
        _wakelockSession.setPlaying(playing);
        final wasPlaying = _playingNow;
        _playingNow = playing;
        if (_zapping) {
          // A channel switch is in flight: this event may
          // still belong to the channel being left, so it
          // must not drive the start / interruption state
          // machine. _zapTo reconciles from _playingNow
          // when the switch completes.
          return;
        }
        if (playing) {
          _playing = true;
          _watchdog?.cancel();
          // A (re)start clears any interruption state
          // (plan 80): playback is running again, whether it
          // recovered on its own or the user resumed it.
          _stallTimer?.cancel();
          _bufferingSincePlaying = false;
          if (_interrupted && mounted) {
            setState(() {
              _interrupted = false;
              _interruptDetail = null;
            });
          }
        } else if (wasPlaying) {
          _onPlaybackStopped();
        }
      }),
    );
    _subscriptions.add(
      _player.stream.buffering.listen((buffering) {
        _diag(DiagCategory.playback, 'player: buffering=$buffering');
        if (_playingNow) {
          // Buffering while mpv is trying to play is the
          // signature the plan-78 stalls left just before
          // mpv stopped (plan 80); buffering clearing again
          // while playing is a recovery and clears it.
          _bufferingSincePlaying = buffering;
        }
      }),
    );
    _subscriptions.add(
      _player.stream.completed.listen((completed) {
        _diag(DiagCategory.playback, 'player: completed=$completed');
        _completed = completed;
        if (completed) _maybeAutoPlayNextEpisode();
      }),
    );
    _subscriptions.add(
      _player.stream.position.listen((position) {
        final previous = _lastPosition;
        _lastPosition = position;
        _maybeCmAutoSkip(position, previous);
        _maybeUpdateNextEpisodeCard(position);
      }),
    );
    _subscriptions.add(
      _player.stream.tracks.listen((tracks) {
        _diag(
          DiagCategory.playback,
          'player: tracks: video=${tracks.video.length} '
          'audio=${tracks.audio.length} subtitle=${tracks.subtitle.length} '
          '(real audio='
          '${realTrackIds([for (final t in tracks.audio) t.id]).length} '
          'real subtitle='
          '${realTrackIds([for (final t in tracks.subtitle) t.id]).length})',
        );
        for (final track in tracks.audio) {
          _diag(
            DiagCategory.playback,
            'player: audio track: id=${track.id} codec=${track.codec} '
            'channels=${track.channelscount} language=${track.language}',
          );
        }
        for (final track in tracks.subtitle) {
          _diag(
            DiagCategory.playback,
            'player: subtitle track: id=${track.id} codec=${track.codec} '
            'language=${track.language}',
          );
        }
        if (mounted) setState(() => _tracks = tracks);
        // Re-resolve the caption selection against the settled
        // track list: applies the forced-off default, or the
        // track the user asked for before the list arrived.
        _applySubtitleSelection();
      }),
    );
    _subscriptions.add(
      _player.stream.track.listen((track) {
        if (mounted) setState(() => _selectedTrack = track);
      }),
    );
    _subscriptions.add(
      _player.stream.error.listen((error) {
        _diag(DiagCategory.playback, 'player: error: $error');
        if (_zapping) {
          // An error surfacing during a channel switch may
          // belong to the channel being left (its proxy is
          // closing): it must not cancel the new channel's
          // watchdog or cover the new channel with the
          // start error. The switch's own open arbitrates
          // the new channel's start.
          _diag(
            DiagCategory.playback,
            'player: ignoring an error during a channel switch',
          );
          return;
        }
        if (!playerErrorIsFatal(
          error,
          live: widget.live,
          alreadyPlaying: _playing,
        )) {
          // A seek complaint the policy classes as benign
          // (plan 43, extended after 1.4.0): live viewing,
          // where the stream is unseekable by design, or any
          // playback already under way, where the complaint
          // can only be answering a seek and mpv keeps
          // playing. Leave the watchdog running as the
          // arbiter of a start that never reaches playback.
          _diag(
            DiagCategory.playback,
            'player: ignoring the seek complaint '
            '(live=${widget.live}, alreadyPlaying=$_playing)',
          );
          return;
        }
        _wakelockSession.setPlaying(false);
        _watchdog?.cancel();
        if (!mounted) return;
        if (_playing) {
          // The failure arrived after playback had started
          // (plan 80): an interruption, not a failed start.
          // Keep the frozen frame and offer the in-place
          // resume instead of replacing the screen with the
          // start-failure message.
          setState(() {
            _interrupted = true;
            _interruptDetail = error;
          });
        } else if (_error == null) {
          setState(() => _error = error);
        }
      }),
    );
    _observeSeekable();
    _open();
    _loadChapters();
    // The watched programme's reservation state decides
    // what the record controls offer (user-fork addition,
    // 2026-11-26): ask for it as the screen opens. A
    // viewing without a state query — recordings — simply
    // keeps the empty state.
    unawaited(_refreshProgrammeState());
    // The portrait panel's programme (user-fork
    // addition, 2026-12-03): asked for as the screen
    // opens, like the reservation state beside it.
    unawaited(_refreshLiveProgramme());
  }

  void _onStartTimeout() {
    if (!mounted || _playing || _error != null) return;
    _diag(
      DiagCategory.playback,
      'player: no playback within ${startTimeout.inSeconds} seconds; '
      'showing a timeout error',
    );
    setState(
      () => _error =
          '再生が開始できませんでした (${startTimeout.inSeconds} 秒以内に'
          '映像が届きませんでした)。',
    );
  }

  /// A playing→stopped transition (plan 80): when the
  /// policy classes it as a mid-stream death, give mpv a
  /// grace period to recover on its own before surfacing
  /// anything.
  void _onPlaybackStopped() {
    if (!playbackStoppedEarly(
      alreadyPlaying: _playing,
      completed: _completed,
      bufferedBeforeStop: _bufferingSincePlaying,
    )) {
      return;
    }
    _diag(
      DiagCategory.playback,
      'player: playback stopped after buffering without '
      'completing; watching for a recovery for '
      '${stallTimeout.inSeconds} seconds (plan 80)',
    );
    _stallTimer?.cancel();
    _stallTimer = Timer(stallTimeout, _onStallTimeout);
  }

  void _onStallTimeout() {
    if (!mounted || _playingNow || _completed || _error != null) {
      return;
    }
    _diag(
      DiagCategory.playback,
      'player: playback did not recover; showing the '
      'interruption notice (plan 80)',
    );
    setState(() => _interrupted = true);
  }

  /// Re-establishes playback after an interruption, in
  /// place (plan 80): the session — authentication, the
  /// loopback proxy and all — is still alive (only leaving
  /// the screen stops it), so resuming re-opens the same
  /// stream URL on the same player and, for a recording,
  /// starts from the last observed position. The title is
  /// never re-opened from the list, and nothing is
  /// re-asked. The player's properties (cache mode, sid)
  /// persist across the re-open; the track listener
  /// re-applies the caption selection when the new track
  /// list settles, exactly as at the first open.
  Future<void> _resume() async {
    if (_zapping || _opening) return;
    _diag(
      DiagCategory.playback,
      'player: resuming after an interruption at '
      '${_lastPosition.inSeconds}s (live=${widget.live})',
    );
    _stallTimer?.cancel();
    setState(() {
      _interrupted = false;
      _interruptDetail = null;
    });
    // The resume's open holds the same in-flight flag as a
    // switch's open (import adjustment, 2026-11-23): without
    // it a channel switch could start while this open is
    // still landing, and the two opens would race on the one
    // player — the switch stops the session this open is
    // reopening.
    _opening = true;
    try {
      await _player.open(
        Media(
          _session.mediaUri.toString(),
          start: (!widget.live && _lastPosition > Duration.zero)
              ? _lastPosition
              : null,
        ),
      );
      _opening = false;
      _diag(DiagCategory.playback, 'player: resume open completed');
    } catch (e) {
      _opening = false;
      _diag(DiagCategory.playback, 'player: resume failed: $e');
      if (mounted) {
        setState(() {
          _interrupted = true;
          _interruptDetail = '$e';
        });
      }
    }
  }

  /// A key event for channel movement (desktop): the up
  /// key moves to the previous channel, the down key to
  /// the next, and the event is claimed, so the desktop
  /// controls do not also take it (their up / down keys
  /// are volume there; the on-screen volume control keeps
  /// working). Anything else — and any key while a menu
  /// or dialog sits over this screen, or while a switch
  /// or an open is in flight — passes through untouched.
  /// The keys stay live on the start error, so a channel
  /// whose start failed can be left by key as well as by
  /// tap.
  bool _onZapKeyEvent(services.KeyEvent event) {
    if (event is! services.KeyDownEvent) return false;
    if (_zapping || _opening) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    if (event.logicalKey == services.LogicalKeyboardKey.arrowUp) {
      _zapBy(-1);
      return true;
    }
    if (event.logicalKey == services.LogicalKeyboardKey.arrowDown) {
      _zapBy(1);
      return true;
    }
    return false;
  }

  /// Moves [delta] channels from the current one, wrapping
  /// at the band's ends (see player_zap_policy).
  void _zapBy(int delta) {
    if (!_canZap || _zapping || _opening) return;
    _zapTo(
      zapIndexAfter(
        current: _zapIndex,
        delta: delta,
        count: widget.zapTargets!.length,
      ),
    );
  }

  /// A right click (a secondary mouse button press) on
  /// the viewing area opens the channel list (user-fork
  /// addition): the whole band as a menu, where the
  /// header strip only reaches the neighbouring channels
  /// and the up / down keys step one at a time. The
  /// listener only observes — it never takes the event —
  /// so the controls keep every pointer event they
  /// already handle, and a press that is not a right
  /// click, or a screen that cannot zap, passes by
  /// unnoticed.
  ///
  /// A touch long press opens the same list (user-fork
  /// addition, 2026-11-26): a phone has no right click,
  /// so the viewer holds the viewing area instead. The
  /// hold is timed from this same observing listener —
  /// never a gesture recogniser — so the controls' own
  /// taps and drags are not competed for; a press that
  /// lifts early or wanders past the touch slop is a
  /// tap or a drag, not a hold, and opens nothing.
  void _onPlayerPointerDown(PointerDownEvent event) {
    if ((event.buttons & kSecondaryMouseButton) != 0) {
      unawaited(_showZapChannelList(event.position));
      return;
    }
    if (event.kind == PointerDeviceKind.touch &&
        (event.buttons & kPrimaryButton) != 0) {
      _zapLongPressPointer = event.pointer;
      _zapLongPressStart = event.position;
      _zapLongPressTimer?.cancel();
      _zapLongPressTimer = Timer(kLongPressTimeout, _onZapLongPressFired);
    }
  }

  /// The held touch reached the long-press timeout
  /// still down: open the channel list where the press
  /// began, under the same conditions as a right click
  /// ([_showZapChannelList] itself gates on them).
  void _onZapLongPressFired() {
    _zapLongPressTimer = null;
    final start = _zapLongPressStart;
    _zapLongPressPointer = null;
    _zapLongPressStart = null;
    if (start != null && mounted) {
      unawaited(_showZapChannelList(start));
    }
  }

  /// Ends a tracked long press without opening the
  /// list: the finger lifted or the press was
  /// cancelled before the timeout.
  void _onPlayerPointerEnd(PointerEvent event) {
    if (event.pointer != _zapLongPressPointer) return;
    _zapLongPressTimer?.cancel();
    _zapLongPressTimer = null;
    _zapLongPressPointer = null;
    _zapLongPressStart = null;
  }

  /// A tracked press that wanders past the touch slop
  /// is a drag (the controls' seek and the like), not
  /// a hold: it stops being a long press.
  void _onPlayerPointerMove(PointerMoveEvent event) {
    if (event.pointer != _zapLongPressPointer) return;
    final start = _zapLongPressStart;
    if (start != null && (event.position - start).distance > kTouchSlop) {
      _onPlayerPointerEnd(event);
    }
  }

  /// Records the programme now on air on the channel
  /// being watched (user-fork addition, 2026-11-26):
  /// runs the current channel's record action — the live
  /// side's reservation creation — and reports what it
  /// came to as a snackbar, the way the reservation
  /// screens report a create. The action is read from
  /// the zap index as it stands, so after a channel
  /// switch it records the new channel's programme. A
  /// press while a record, a switch or an open is in
  /// flight does nothing (see player_record_policy).
  Future<void> _recordCurrentProgramme() async {
    final record = _currentRecordAction;
    if (!_canRecord || record == null) return;
    _diag(
      DiagCategory.playback,
      'player: recording the programme on '
      '${widget.zapTargets![_zapIndex].name}',
    );
    setState(() => _recordBusy = true);
    LiveRecordResult result;
    try {
      result = await record();
    } catch (e) {
      _diag(DiagCategory.playback, 'player: record action failed: $e');
      result = LiveRecordResult.failed;
    }
    if (!mounted) return;
    setState(() => _recordBusy = false);
    _diag(
      DiagCategory.playback,
      'player: record on ${widget.zapTargets![_zapIndex].name} '
      'came to ${result.name}',
    );
    showSnack(context, liveRecordResultMessage(result));
    // The reservation the press just made (or found)
    // changes what the controls offer: ask again.
    unawaited(_refreshProgrammeState());
  }

  /// The record controls' one press (user-fork addition,
  /// 2026-11-26): records the programme while it has no
  /// reservation, and stops it — recording or reservation
  /// — while it has one, following the state the last
  /// query reported (see _programmeState).
  Future<void> _programmeAction() async {
    switch (_programmeState) {
      case LiveProgrammeReservationState.none:
        await _recordCurrentProgramme();
      case LiveProgrammeReservationState.reserved:
      case LiveProgrammeReservationState.recording:
        await _confirmAndStopProgramme();
    }
  }

  /// Stops the programme being watched (user-fork
  /// addition, 2026-11-26): a recording in progress, or
  /// a reservation not yet started. The confirmation is
  /// the reservation list's delete flow — the shared
  /// confirmDialog, an action for a title and a
  /// 〜しますか？ question — with the wording split by
  /// what is being stopped, and the stop itself is the
  /// current channel's stop action (the live side's
  /// delete of the programme's reservation). The result
  /// is reported as a snackbar, like the create beside
  /// it, and the state is asked again afterwards.
  Future<void> _confirmAndStopProgramme() async {
    final stop = _currentStopAction;
    if (!_canStop || stop == null) return;
    final recording =
        _programmeState == LiveProgrammeReservationState.recording;
    final ok = await confirmDialog(
      context,
      title: recording ? '録画を停止' : '予約を取り消し',
      message: recording ? 'この番組の録画を停止しますか？' : 'この番組の予約を取り消しますか？',
      confirmLabel: recording ? '録画停止' : '取り消し',
    );
    if (!ok || !mounted) return;
    // The viewer may have zapped while the dialog stood:
    // the stop belongs to the channel it was asked on.
    if (_currentStopAction != stop) return;
    _diag(
      DiagCategory.playback,
      'player: stopping the programme on '
      '${widget.zapTargets![_zapIndex].name}',
    );
    setState(() => _recordBusy = true);
    LiveRecordStopResult result;
    try {
      result = await stop();
    } catch (e) {
      _diag(DiagCategory.playback, 'player: stop action failed: $e');
      result = LiveRecordStopResult.failed;
    }
    if (!mounted) return;
    setState(() => _recordBusy = false);
    _diag(
      DiagCategory.playback,
      'player: stop on ${widget.zapTargets![_zapIndex].name} '
      'came to ${result.name}',
    );
    showSnack(context, liveRecordStopResultMessage(result));
    unawaited(_refreshProgrammeState());
  }

  /// Asks the channel being watched for its programme's
  /// reservation state and holds the answer in
  /// [_programmeState] (user-fork addition, 2026-11-26).
  /// Runs when the screen opens, when a channel switch
  /// lands, and after each record / stop. A channel
  /// carrying no query clears the state. An answer that
  /// lands after a newer query started, or after the
  /// viewer zapped to another channel, is dropped — the
  /// same late-answer guard the recording switch keeps
  /// for its chapters.
  Future<void> _refreshProgrammeState() async {
    final query = _currentStateQuery;
    if (query == null) {
      if (_programmeState != LiveProgrammeReservationState.none && mounted) {
        setState(() => _programmeState = LiveProgrammeReservationState.none);
      }
      return;
    }
    final ticket = ++_programmeStateTicket;
    final index = _zapIndex;
    LiveProgrammeReservationState result;
    try {
      result = await query();
    } catch (e) {
      _diag(DiagCategory.playback, 'player: programme state query failed: $e');
      result = LiveProgrammeReservationState.none;
    }
    if (!mounted || ticket != _programmeStateTicket || index != _zapIndex) {
      return;
    }
    setState(() => _programmeState = result);
  }

  /// Asks the channel being watched for the programme
  /// now on air and holds the answer in [_liveProgramme]
  /// (user-fork addition, 2026-12-03). Runs when the
  /// screen opens, when a channel switch lands, and when
  /// the standing programme's end passes. A channel
  /// carrying no query clears the programme. A late
  /// answer — a newer query started, or the viewer
  /// zapped on — is dropped, the guard
  /// [_refreshProgrammeState] keeps for its own query.
  Future<void> _refreshLiveProgramme() async {
    final query = _currentProgrammeQuery;
    if (query == null) {
      _liveProgrammeTimer?.cancel();
      if (_liveProgramme != null && mounted) {
        setState(() => _liveProgramme = null);
      }
      return;
    }
    final ticket = ++_liveProgrammeTicket;
    final index = _zapIndex;
    PlayerLiveProgramme? result;
    try {
      result = await query();
    } catch (e) {
      _diag(DiagCategory.playback, 'player: programme query failed: $e');
      result = null;
    }
    if (!mounted || ticket != _liveProgrammeTicket || index != _zapIndex) {
      return;
    }
    setState(() => _liveProgramme = result);
    _scheduleLiveProgrammeRefresh(result);
  }

  /// Schedules the next programme query for the moment
  /// the standing programme ends, plus a small grace
  /// for the guide to turn over: the portrait panel then
  /// takes the successor over on its own. No programme —
  /// nothing to follow; the next open or channel switch
  /// asks again.
  void _scheduleLiveProgrammeRefresh(PlayerLiveProgramme? programme) {
    _liveProgrammeTimer?.cancel();
    if (programme == null) return;
    final delay =
        programme.end.difference(DateTime.now()) +
        const Duration(seconds: 5);
    _liveProgrammeTimer = Timer(
      delay.isNegative ? const Duration(seconds: 5) : delay,
      () => unawaited(_refreshLiveProgramme()),
    );
  }

  /// Shows the band's channels as a menu at [position]
  /// and zaps to the picked one. The channel being
  /// watched carries the check, the same mark the speed
  /// and audio menus use; picking it is a no-op through
  /// [_zapTo], like stepping back onto the same channel.
  /// Opening the menu puts a route over this screen,
  /// which also holds the zap keys back until it closes
  /// (see _onZapKeyEvent). Like the keys, the list stays
  /// available on the start error, so a channel whose
  /// start failed can be left this way too.
  ///
  /// Ahead of the channels sits the programme item,
  /// while the viewing offers the programme actions: it
  /// works on the programme now on air on the channel
  /// being watched — recording it while it has no
  /// reservation, stopping it while it has one (see
  /// _programmeAction) — under the label the state calls
  /// for. It rides the menu's own availability, so it is
  /// there on the start error as well — the reservation
  /// is about the broadcast programme, which is on air
  /// whether or not this screen's stream started.
  Future<void> _showZapChannelList(Offset position) async {
    if (!_canZap || _zapping || _opening) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    final targets = widget.zapTargets!;
    final overlay = Overlay.of(context).context.findRenderObject()!;
    // The menu value of the programme item: the channels
    // answer with their index (zero and up), so a
    // negative value can never be one of them.
    const programmeActionValue = -1;
    final selected = await showMenu<int>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 0, 0),
        Offset.zero & (overlay as RenderBox).size,
      ),
      items: [
        if (_recordOffered) ...[
          PopupMenuItem<int>(
            value: programmeActionValue,
            enabled: !_recordBusy,
            child: Row(
              children: [
                Icon(liveProgrammeActionIcon(_programmeState), size: 18),
                const SizedBox(width: 8),
                Text(liveProgrammeActionLabel(_programmeState)),
              ],
            ),
          ),
          const PopupMenuDivider(),
        ],
        for (var i = 0; i < targets.length; i++)
          CheckedPopupMenuItem<int>(
            value: i,
            checked: i == _zapIndex,
            child: Text(
              targets[i].name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    if (selected == programmeActionValue) {
      unawaited(_programmeAction());
    } else {
      _zapTo(selected);
    }
  }

  /// Switches playback to the zap target at [index], in
  /// place: the current session stops, the target's
  /// session starts and opens on this screen's player, and
  /// the header follows. A start that fails lands on the
  /// start error this screen already shows for a failed
  /// open — the header strip stays, so the viewer can move
  /// back — and a switch that finishes after the screen
  /// went away stops the session it started, like the
  /// launcher does with a late start.
  ///
  /// The switch stays in flight until the new channel's
  /// open completes: player events arriving meanwhile may
  /// belong to the channel being left, so the listeners
  /// hold them back from the start / interruption state
  /// machine, and this method reconciles the playing
  /// state from the latest event when it lands.
  Future<void> _zapTo(int index) async {
    if (!_canZap || _zapping || _opening || index == _zapIndex) return;
    final target = widget.zapTargets![index];
    _diag(
      DiagCategory.playback,
      'player: zapping to channel ${target.name} '
      '(index $index of ${widget.zapTargets!.length})',
    );
    setState(() => _zapping = true);
    try {
      await _session.stop();
    } catch (e) {
      _diag(DiagCategory.playback, 'player: zap: old session stop failed: $e');
    }
    if (!mounted) return;
    final PlaybackSession newSession;
    try {
      newSession = await target.start();
    } catch (e) {
      _diag(DiagCategory.playback, 'player: zap: start failed: $e');
      if (mounted) {
        setState(() {
          _zapping = false;
          _error = '$e';
        });
      }
      return;
    }
    if (!mounted) {
      await newSession.stop();
      return;
    }
    _session = newSession;
    // The new channel starts the way the first one did:
    // the watchdog arbitrates its start, and the playing /
    // interruption signals begin clean. The player's own
    // properties persist across the switch, and _open
    // re-pins what it pins at every open.
    _watchdog?.cancel();
    _watchdog = Timer(startTimeout, _onStartTimeout);
    _stallTimer?.cancel();
    _liveProgrammeTimer?.cancel();
    _playing = false;
    _playingNow = false;
    _completed = false;
    _bufferingSincePlaying = false;
    setState(() {
      _zapIndex = index;
      _interrupted = false;
      _interruptDetail = null;
      _error = null;
      _liveProgramme = null;
      _tracks = const Tracks();
      _selectedTrack = const Track();
    });
    await _open();
    if (!mounted) return;
    setState(() {
      _zapping = false;
      // Player events were held back while the switch was
      // in flight; if the new channel already reached
      // playing in that window, take up the started state
      // the playing listener would have set.
      if (_playingNow) {
        _playing = true;
        _watchdog?.cancel();
      }
    });
    // The new channel's programme carries its own
    // reservation state: ask for it, so the record
    // controls follow the switch.
    unawaited(_refreshProgrammeState());
    // And its own programme for the portrait panel.
    unawaited(_refreshLiveProgramme());
  }

  /// Switches playback to the recording at [index], in
  /// place (user-fork addition, 2026-11-26): the current
  /// session stops, the picked title's session starts and
  /// opens on this screen's player, and the heading and
  /// the standing list follow — [_zapTo]'s shape, for the
  /// recorded list.
  ///
  /// Leaving a title reports where its viewing stopped,
  /// exactly as leaving the screen does (plan 102): the
  /// position is decided from the fields as they stand
  /// and sent with the leaving title's own sink before
  /// anything is swapped. The report goes even when the
  /// switch then fails — the viewing did end at that
  /// position either way — and a failed start lands on
  /// the start error with the list still at hand, so the
  /// viewer can pick the title again (its recorded resume
  /// point now includes the viewing just ended) or move
  /// elsewhere. A switch that finishes after the screen
  /// went away stops the session it started, like the
  /// launcher does with a late start.
  ///
  /// The switch stays in flight until the new title's
  /// open completes, under the same [_zapping] flag as a
  /// channel zap: player events arriving meanwhile may
  /// belong to the title being left, so the listeners
  /// hold them back from the start / interruption state
  /// machine, and this method reconciles the playing
  /// state from the latest event when it lands.
  Future<void> _switchToRecord(int index) async {
    if (!_canSwitchRecords || _zapping || _opening || index == _recordIndex) {
      return;
    }
    final target = widget.recordTargets![index];
    _diag(
      DiagCategory.playback,
      'player: switching to recording ${target.name} '
      '(index $index of ${widget.recordTargets!.length})',
    );
    final report = _resumePositionToReport();
    if (report != null) _reportResumePosition(report);
    setState(() => _zapping = true);
    try {
      await _session.stop();
    } catch (e) {
      _diag(
        DiagCategory.playback,
        'player: record switch: old session stop failed: $e',
      );
    }
    if (!mounted) return;
    final PlaybackSession newSession;
    try {
      newSession = await target.start();
    } catch (e) {
      _diag(DiagCategory.playback, 'player: record switch: start failed: $e');
      if (mounted) {
        setState(() {
          _zapping = false;
          _error = '$e';
        });
      }
      return;
    }
    if (!mounted) {
      await newSession.stop();
      return;
    }
    _session = newSession;
    // The new title's own playback terms take over: its
    // open position, its resume sink and its chapter
    // loader. The chapter points and the CM auto skip's
    // per-title state belong to the title being left and
    // start over; the player's own properties persist
    // across the switch, and _open re-pins what it pins
    // at every open.
    _initialStart = target.initialStart;
    _resumeSink = target.onResumePosition;
    _chapterLoader = target.loadChapters;
    _watchdog?.cancel();
    _watchdog = Timer(startTimeout, _onStartTimeout);
    _stallTimer?.cancel();
    _playing = false;
    _playingNow = false;
    _completed = false;
    _bufferingSincePlaying = false;
    _lastPosition = Duration.zero;
    _chapters = const [];
    _cmSuppressedRunStart = null;
    _cmAutoSkipPendingTarget = null;
    _nextEpisodeDismissed = false;
    _nextEpisodeCardShown = false;
    _nextEpisodeAutoPlayFired = false;
    setState(() {
      _recordIndex = index;
      _interrupted = false;
      _interruptDetail = null;
      _error = null;
      _tracks = const Tracks();
      _selectedTrack = const Track();
    });
    await _open();
    if (!mounted) return;
    _loadChapters();
    setState(() {
      _zapping = false;
      // Player events were held back while the switch was
      // in flight; if the new title already reached
      // playing in that window, take up the started state
      // the playing listener would have set.
      if (_playingNow) {
        _playing = true;
        _watchdog?.cancel();
      }
    });
  }

  /// Applies the caption selection for the current toggle
  /// state (plan 53): the first caption track when on, and
  /// mpv's no-track selection when off — the off case is what
  /// keeps mpv's language-based auto-selection from turning
  /// captions on by itself.
  Future<void> _applySubtitleSelection() async {
    final id = subtitleTrackIdToSelect(
      subtitlesOn: _subtitlesOn,
      subtitleTrackIds: [for (final track in _realSubtitleTracks) track.id],
    );
    try {
      if (id == null) {
        await _player.setSubtitleTrack(SubtitleTrack.no());
      } else {
        await _player.setSubtitleTrack(
          _realSubtitleTracks.firstWhere((track) => track.id == id),
        );
      }
    } catch (e) {
      _diag(DiagCategory.playback, 'player: subtitle selection failed: $e');
    }
  }

  void _toggleSubtitles() {
    setState(() => _subtitlesOn = !_subtitlesOn);
    _diag(
      DiagCategory.playback,
      'player: subtitles ${_subtitlesOn ? 'on' : 'off'} (user toggle)',
    );
    _applySubtitleSelection();
  }

  Future<void> _selectAudioTrack(int index) async {
    if (index < 0 || index >= _realAudioTracks.length) return;
    final track = _realAudioTracks[index];
    _diag(
      DiagCategory.playback,
      'player: audio track -> ${audioTrackLabel(index)} (id=${track.id})',
    );
    try {
      await _player.setAudioTrack(track);
    } catch (e) {
      _diag(DiagCategory.playback, 'player: audio selection failed: $e');
    }
  }

  /// Applies a user-chosen playback rate (plan 86, plan 85
  /// item 7). mpv pitch-corrects the audio at these rates,
  /// so speech stays intelligible; the proxy and the stream
  /// are untouched — the demuxer just consumes faster.
  Future<void> _selectPlaybackRate(double rate) async {
    if (rate == _playbackRate) return;
    setState(() => _playbackRate = rate);
    _diag(
      DiagCategory.playback,
      'player: playback rate -> ${playbackSpeedLabel(rate)} '
      '(user selection)',
    );
    try {
      await _player.setRate(rate);
    } catch (e) {
      _diag(DiagCategory.playback, 'player: rate change failed: $e');
    }
  }

  int get _selectedAudioIndex => selectedAudioIndex(
    selectedId: _selectedTrack.audio.id,
    trackIds: [for (final track in _realAudioTracks) track.id],
  );

  /// Follows mpv's `seekable` property into [_seekable]
  /// (player UI follow-up): the recorded screen's skip
  /// buttons' enable signal. mpv re-evaluates the property
  /// as the demuxer settles, so this is an observation,
  /// not a one-shot read.
  Future<void> _observeSeekable() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    try {
      await platform.observeProperty('seekable', (value) async {
        final seekable = isSeekablePropertyValue(value);
        if (seekable != _seekable.value) {
          _diag(
            DiagCategory.playback,
            'player: seekable=$value; skip buttons '
            '${seekable ? 'enabled' : 'disabled'}',
          );
          _seekable.value = seekable;
        }
      });
    } catch (e) {
      _diag(DiagCategory.playback, 'player: seekable observation failed: $e');
    }
  }

  /// Seeks by [offset] (±[skipSeekStep]) from the current
  /// position (player UI follow-up). Reached only through
  /// the skip buttons, which stay disabled while [_seekable]
  /// is false; a refusal that still comes back lands on the
  /// error stream and is classified there (see
  /// player_error_policy), so it cannot fail a playback
  /// already under way.
  Future<void> _skipSeek(Duration offset) async {
    final target = skipSeekTarget(
      position: _player.state.position,
      offset: offset,
      duration: _player.state.duration,
    );
    _diag(
      DiagCategory.playback,
      'player: skip seek by ${offset.inSeconds}s '
      'to ${target.inSeconds}s',
    );
    try {
      await _player.seek(target);
    } catch (e) {
      _diag(DiagCategory.playback, 'player: skip seek failed: $e');
    }
  }

  /// Seeks to an absolute [target] (plan 147): the TV
  /// controls' seek bar steps from the current position
  /// through player_seek_policy and lands here. A refusal
  /// is classified on the error stream like a skip's (see
  /// [_skipSeek]).
  Future<void> _seekToPosition(Duration target) async {
    _diag(
      DiagCategory.playback,
      'player: seek to ${target.inSeconds}s (plan 147)',
    );
    try {
      await _player.seek(target);
    } catch (e) {
      _diag(DiagCategory.playback, 'player: seek failed: $e');
    }
  }

  /// Loads the recording's chapter points once (plan
  /// 112). Runs beside the open, not before it: playback
  /// starts without waiting, and the chapter controls
  /// join the transport rows when the points land. Any
  /// failure — including a synchronous throw from the
  /// loader resolving the unit's services through the
  /// caller's ref — is logged and dropped.
  ///
  /// A switch to another recording runs this again with
  /// that title's loader (see _switchToRecord): a load
  /// that lands after the viewer has already moved on is
  /// dropped, so a slow title's points never settle on
  /// the title now playing.
  Future<void> _loadChapters() async {
    final loader = _chapterLoader;
    if (loader == null || widget.live) return;
    try {
      final chapters = await loader();
      _diag(
        DiagCategory.playback,
        'player: chapters: ${chapters.length} points loaded (plan 112)',
      );
      if (mounted && chapters.isNotEmpty && identical(loader, _chapterLoader)) {
        setState(() => _chapters = chapters);
      }
    } catch (e) {
      _diag(DiagCategory.playback, 'player: chapter load failed: $e');
    }
  }

  /// Seeks to the next or previous chapter point (plan
  /// 112), chosen from the player's current position by
  /// player_chapter_policy. Reached only through the
  /// chapter buttons, which exist only when the title
  /// has points and follow the same seekable signal as
  /// the skip buttons; a side with no point is a no-op.
  Future<void> _seekToChapter({required bool forward}) async {
    final position = _player.state.position;
    final target = forward
        ? nextChapterTarget(chapters: _chapters, position: position)
        : previousChapterTarget(chapters: _chapters, position: position);
    if (target == null) {
      _diag(
        DiagCategory.playback,
        'player: chapter seek ${forward ? 'next' : 'previous'}: '
        'no point from ${position.inSeconds}s (plan 112)',
      );
      return;
    }
    _diag(
      DiagCategory.playback,
      'player: chapter seek ${forward ? 'next' : 'previous'} '
      'to ${target.inSeconds}s (plan 112)',
    );
    try {
      await _player.seek(target);
    } catch (e) {
      _diag(DiagCategory.playback, 'player: chapter seek failed: $e');
    }
  }

  /// CM auto skip (user-fork addition): on each position
  /// report, when the setting is on and this is a
  /// recording with chapter points, ask
  /// player_cm_autoskip_policy whether the position sits
  /// in a commercial-break run and seek past it. Runs
  /// beside playback, never in its way: every guard
  /// failure is a silent no-op, and a failed seek only
  /// logs.
  ///
  /// A position jump the pending auto skip seek does
  /// not explain is a manual seek (a chapter button, a
  /// ±10 s skip, the seek bar): when it lands inside a
  /// run, that run is suppressed for the rest of this
  /// playback, so the viewer can rewind into a break
  /// and watch it without being skipped out of it again.
  void _maybeCmAutoSkip(Duration position, Duration previous) {
    if (!_cmAutoSkipEnabled || widget.live || _chapters.isEmpty) return;
    final duration = _player.state.duration;
    if (duration <= Duration.zero) return;
    final pending = _cmAutoSkipPendingTarget;
    if (pending != null) {
      if (position < pending) return;
      _cmAutoSkipPendingTarget = null;
    } else if ((position - previous).abs() > const Duration(seconds: 2)) {
      final runStart = cmRunStartAt(
        chapters: _chapters,
        position: position,
        duration: duration,
      );
      if (runStart != null) _cmSuppressedRunStart = runStart;
    }
    if (!_playingNow || _completed) return;
    final target = cmAutoSkipTarget(
      chapters: _chapters,
      position: position,
      duration: duration,
      suppressedRunStart: _cmSuppressedRunStart,
    );
    if (target == null) return;
    _cmAutoSkipPendingTarget = target;
    _diag(
      DiagCategory.playback,
      'player: CM auto skip from ${position.inSeconds}s '
      'to ${target.inSeconds}s (user-fork addition)',
    );
    unawaited(_seekForCmAutoSkip(target));
  }

  Future<void> _seekForCmAutoSkip(Duration target) async {
    try {
      await _player.seek(target);
    } catch (e) {
      _diag(DiagCategory.playback, 'player: CM auto skip seek failed: $e');
      if (_cmAutoSkipPendingTarget == target) {
        _cmAutoSkipPendingTarget = null;
      }
    }
  }

  /// Next-episode card (user-fork addition): on each
  /// position report, ask player_next_episode_policy
  /// whether the card shows for the title now playing
  /// and flip [_nextEpisodeCardShown] only on a change.
  /// Position-based only, like the policy says: a seek
  /// into the lead-in window shows the card, a seek
  /// back out hides it, and nothing here ever starts
  /// the next episode — that is the completion's job
  /// (see _maybeAutoPlayNextEpisode).
  void _maybeUpdateNextEpisodeCard(Duration position) {
    final show = nextEpisodeCardShouldShow(
      enabled: _nextEpisodeAutoPlayEnabled,
      live: widget.live,
      playing: _playingNow,
      completed: _completed,
      dismissed: _nextEpisodeDismissed,
      hasNext: _nextEpisodeIndex != null,
      position: position,
      duration: _player.state.duration,
    );
    if (show == _nextEpisodeCardShown || !mounted) return;
    setState(() => _nextEpisodeCardShown = show);
  }

  /// Next-episode auto-play (user-fork addition): the
  /// completion signal has landed for the title now
  /// playing — ask player_next_episode_policy whether
  /// the switch runs, and run it through the standing
  /// in-place switch ([_switchToRecord]), so the new
  /// title opens on its own terms (its resume point,
  /// its quality, its chapters) exactly as a switch
  /// from the recorded list does. A manual stop or a
  /// close never reaches here: leaving tears the
  /// player down without a completion, and this
  /// decision is only ever asked on the signal itself.
  void _maybeAutoPlayNextEpisode() {
    if (_nextEpisodeAutoPlayFired || !mounted) return;
    final next = _nextEpisodeIndex;
    final run = nextEpisodeAutoPlayShouldRun(
      enabled: _nextEpisodeAutoPlayEnabled,
      live: widget.live,
      dismissed: _nextEpisodeDismissed,
      hasNext: next != null,
      switchInFlight: _zapping || _opening,
    );
    if (!run) return;
    _nextEpisodeAutoPlayFired = true;
    _diag(
      DiagCategory.playback,
      'player: next-episode auto-play to ${widget.recordTargets![next!].name} '
      '(index $next of ${widget.recordTargets!.length})',
    );
    unawaited(_switchToRecord(next!));
  }

  /// Dismisses the next-episode card for the title now
  /// playing: the card goes away and this title's
  /// auto-play goes with it (see
  /// [_nextEpisodeDismissed]).
  void _dismissNextEpisodeCard() {
    setState(() {
      _nextEpisodeDismissed = true;
      _nextEpisodeCardShown = false;
    });
  }

  /// Pokes the mpv event loop once the player's handle
  /// exists (plan 139; see app/mpv_compat.dart). The kick is
  /// a backstop beside the synchronous init — its delivery
  /// goes to the log either way, so a field log shows
  /// whether libmpv answered at all. Only ever called on the
  /// legacy path, where the handle getter's initialization
  /// wait completes.
  Future<void> _kickLegacyMpvAfterInit() async {
    try {
      final kicked = kickMpvEventLoop(await _player.handle);
      _diag(
        DiagCategory.playback,
        'player: mpv wakeup kick after init: '
        '${kicked ? 'sent' : 'unavailable'}',
      );
    } catch (e) {
      _diag(DiagCategory.playback, 'player: mpv wakeup kick failed: $e');
    }
  }

  /// Records the decoder state mpv settled on for this start
  /// (plan 139): the hwdec actually in use, the video codec
  /// and whether a video output is configured. Together with
  /// the init timing in [_open], a field log can tell
  /// "stopped in initialization" from "initialized but never
  /// decoded" — the two Fire TV failure shapes of this round.
  /// Best-effort: a failed read is logged and dropped, never
  /// a failed open.
  Future<void> _logDecodeStatus() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    try {
      final hwdecCurrent = await platform.getProperty('hwdec-current');
      final videoCodec = await platform.getProperty('video-codec');
      final voConfigured = await platform.getProperty('vo-configured');
      _diag(
        DiagCategory.playback,
        'player: decode status: hwdec-current=$hwdecCurrent '
        'video-codec=$videoCodec vo-configured=$voConfigured',
      );
    } catch (e) {
      _diag(DiagCategory.playback, 'player: decode status read failed: $e');
    }
  }

  Future<void> _open() async {
    _opening = true;
    _diag(DiagCategory.playback, 'player: opening ${_session.mediaUri}');
    try {
      final platform = _player.platform;
      if (platform is NativePlayer) {
        // The first property round trip doubles as the init
        // readiness probe (plan 139): on the devices the
        // legacy sync init exists for, this is the call the
        // async path was observed never to return from, so
        // its duration goes to the log on every start.
        final initStopwatch = Stopwatch()..start();
        await platform.setProperty(
          'network-timeout',
          '$mpvNetworkTimeoutSeconds',
        );
        initStopwatch.stop();
        _diag(
          DiagCategory.playback,
          'player: mpv init ready in '
          '${initStopwatch.elapsedMilliseconds} ms',
        );
        if (_legacySyncMpvInit) {
          // Pre-open wakeup kick (plan 139; see
          // app/mpv_compat.dart).
          try {
            final kicked = kickMpvEventLoop(await _player.handle);
            _diag(
              DiagCategory.playback,
              'player: mpv wakeup kick before open: '
              '${kicked ? 'sent' : 'unavailable'}',
            );
          } catch (e) {
            _diag(DiagCategory.playback, 'player: mpv wakeup kick failed: $e');
          }
        }
        _diag(
          DiagCategory.playback,
          'player: mpv network-timeout set to '
          '${mpvNetworkTimeoutSeconds}s',
        );
        // Captions follow the toggle (plan 53): pin the subtitle
        // selection to "no track" before the stream opens, so
        // mpv's auto-selection never gets a say. The tracks
        // listener applies the toggle's state — seeded from
        // the stored subtitle default (see
        // player_subtitle_policy.dart) — once the demuxer's
        // track list settles.
        await platform.setProperty('sid', 'no');
        _diag(
          DiagCategory.playback,
          'player: mpv sid pinned to no before open '
          '(captions default: ${_subtitlesOn ? 'on' : 'off'})',
        );
        // The viewer's decode mode (plan 139; see
        // player_hwdec_policy.dart): auto sets nothing and
        // keeps mpv's defaults exactly as they were; the
        // MPEG-2-only mode narrows hwdec-codecs so MPEG-2
        // alone falls back to software decoding; the full
        // software mode pins hwdec off (its video controller
        // was already created without hardware acceleration
        // in initState).
        final hwdecCodecs = hwdecCodecsPropertyFor(_hwdecMode);
        if (hwdecCodecs != null) {
          await platform.setProperty('hwdec-codecs', hwdecCodecs);
        }
        final hwdec = hwdecPropertyFor(_hwdecMode);
        if (hwdec != null) {
          await platform.setProperty('hwdec', hwdec);
        }
        _diag(
          DiagCategory.playback,
          'player: video hwdec mode: ${_hwdecMode.name}'
          '${hwdecCodecs != null ? '; hwdec-codecs=$hwdecCodecs' : ''}'
          '${hwdec != null ? '; hwdec=$hwdec' : ''}',
        );
        // The viewer's volume boost (see
        // player_volume_policy.dart): volume-max is raised
        // to the boost ceiling on every start, so a stored
        // boost level sits inside the range mpv accepts;
        // the boost itself writes the starting volume only
        // when one is chosen, so the unboosted path keeps
        // mpv's default exactly as it was. media_kit's
        // built-in controls clamp their own adjustments to
        // 0–100 — this pre-open write is the only reach
        // past that.
        await platform.setProperty('volume-max', mpvVolumeMaxProperty);
        final volumeBoost = ref.read(volumeBoostProvider);
        final startVolume = mpvVolumePropertyFor(volumeBoost);
        if (startVolume != null) {
          await platform.setProperty('volume', startVolume);
        }
        _diag(
          DiagCategory.playback,
          'player: volume-max=$mpvVolumeMaxProperty'
          '${startVolume != null ? '; volume=$startVolume (boost: ${volumeBoost.name})' : ''}',
        );
        // The viewer's dialogue enhancement (see
        // player_dialogue_policy.dart): on pins the
        // speech-band equalizer chain before open. Off
        // sets nothing and keeps the audio chain exactly
        // as it was. The filter is independent of the
        // volume boost above: `af` and `volume` are
        // separate properties, so an enhanced playback
        // can be boosted too.
        //
        // The write goes through the policy's guarded
        // apply, never a bare setProperty: a filter the
        // bundled libmpv rejects must not fail the
        // start. That is the measured dynaudnorm
        // failure (Windows, 2026-11-30) — the af write
        // threw "Option af: 'dynaudnorm' isn't
        // supported." and the throw aborted the whole
        // open. A rejection is logged here and the open
        // continues without the filter.
        final dialogueApplication = await applyDialogueEnhanceFilter(
          enabled: ref.read(dialogueEnhanceProvider),
          setAudioFilter: (filter) => platform.setProperty('af', filter),
        );
        switch (dialogueApplication) {
          case DialogueFilterApplication.applied:
            _diag(
              DiagCategory.playback,
              'player: dialogue enhance: af=$mpvDialogueEnhanceFilter',
            );
          case DialogueFilterApplication.rejected:
            _diag(
              DiagCategory.playback,
              'player: dialogue enhance filter rejected '
              '(af=$mpvDialogueEnhanceFilter); '
              'continuing without it',
            );
          case DialogueFilterApplication.notRequested:
            _diag(DiagCategory.playback, 'player: dialogue enhance off');
        }
        // The viewer's subtitle style (see
        // player_subtitle_policy.dart): the text size,
        // outline and background box the settings store,
        // pinned before open as sub-* properties. The
        // default settings produce an empty map and write
        // nothing, so an untouched start is unchanged.
        // The writes go through the policy's guarded
        // apply, one guard per property, for the same
        // reason as the dialogue filter above: a style
        // request must never be able to fail a start. A
        // rejection is logged here and the open continues
        // without that property. Whether the outline and
        // background survive the captions' own ASS styles
        // is unverified on a real device (the policy file
        // carries the reasoning); sub-scale is the one
        // property mpv documents as scaling ASS too.
        final subtitleProperties = mpvSubtitleStyleProperties(
          _subtitleSettings,
        );
        final subtitleApplication = await applySubtitleStyleProperties(
          properties: subtitleProperties,
          setProperty: (name, value) => platform.setProperty(name, value),
        );
        _diag(
          DiagCategory.playback,
          'player: subtitle style: '
          '${subtitleApplication.applied.isEmpty ? 'nothing to apply (defaults)' : 'applied ${[for (final name in subtitleApplication.applied) '$name=${subtitleProperties[name]}'].join(', ')}'}'
          '${subtitleApplication.rejected.isEmpty ? '' : '; rejected ${subtitleApplication.rejected.join(', ')} (continuing without them)'}',
        );
        // mpv's cache follows the playback kind (plans 54
        // and 80; see player_cache_policy). Live keeps it
        // off: with the demuxer cache on, an audio track
        // switch on the unseekable live stream never
        // re-engages decoding (measured 30 s and counting),
        // and the proxy's prefetch queue is the jitter
        // buffer. Recordings turn it on, sized by the two
        // demuxer limits, so the demuxer's probe and seek
        // re-reads (plan 78.1) are absorbed locally instead
        // of round-tripping the proxy per hop.
        final cacheMode = mpvCacheMode(live: widget.live);
        await platform.setProperty('cache', cacheMode);
        if (!widget.live) {
          // The forward demuxer limit follows the viewer's
          // playback buffer choice (plan 126); the back limit
          // stays at its long-standing value (backward scans
          // are not link buffering — see player_cache_policy).
          final bufferSeconds = ref.read(playbackBufferProvider);
          final demuxerMaxBytes = recordingDemuxerMaxBytesFor(bufferSeconds);
          await platform.setProperty('demuxer-max-bytes', '$demuxerMaxBytes');
          await platform.setProperty(
            'demuxer-max-back-bytes',
            '$recordingDemuxerMaxBackBytes',
          );
          _diag(
            DiagCategory.playback,
            'player: mpv demuxer-max-bytes=$demuxerMaxBytes '
            '(playback buffer: '
            '${bufferSeconds == playbackBufferStandardSeconds ? 'standard' : '$bufferSeconds s'})',
          );
        }
        _diag(
          DiagCategory.playback,
          'player: mpv cache=$cacheMode (live=${widget.live})',
        );
      }
      final start =
          (!widget.live &&
              _initialStart != null &&
              _initialStart! > Duration.zero)
          ? _initialStart
          : null;
      if (start != null) {
        _diag(
          DiagCategory.playback,
          'player: opening at the resume position ${start.inSeconds}s '
          '(plan 86)',
        );
      }
      await _player.open(Media(_session.mediaUri.toString(), start: start));
      _diag(DiagCategory.playback, 'player: open completed');
      await _logDecodeStatus();
      await _applySubtitleSelection();
      _opening = false;
    } catch (e) {
      _diag(DiagCategory.playback, 'player: open failed: $e');
      if (!playerErrorIsFatal('$e', live: widget.live)) {
        // Same seek complaint as the error-stream path, thrown
        // through open() instead (plan 43): not a failed start.
        _diag(
          DiagCategory.playback,
          'player: ignoring the seek complaint for live viewing',
        );
        _opening = false;
        return;
      }
      _watchdog?.cancel();
      if (mounted) setState(() => _error = '$e');
      _opening = false;
    }
  }

  /// The Material (Android / iOS) controls theme with this
  /// screen's seek bar dimensions (player UI follow-up)
  /// and, for recordings, the ±10 s skip buttons in the
  /// transport row. Built from media_kit's defaults via
  /// copyWith so the gestures and the rest of the stock
  /// behaviour carry over unchanged.
  ///
  /// Outside fullscreen the bottom margins also clear the
  /// system gesture area (plan 105): the seek bar's margin
  /// and the bottom button bar's margin grow by
  /// [bottomViewPadding], the device's bottom view
  /// padding, and the button bar's right margin moves the
  /// fullscreen button in from the corner (see
  /// player_safe_area_policy). Fullscreen needs none of
  /// this: media_kit pads the fullscreen controls by the
  /// safe area itself, under the stock 42 px margins.
  MaterialVideoControlsThemeData _materialControlsTheme({
    required bool fullscreen,
    double bottomViewPadding = 0,
  }) {
    final base = fullscreen
        ? kDefaultMaterialVideoControlsThemeDataFullscreen
        : kDefaultMaterialVideoControlsThemeData;
    var data = base.copyWith(
      seekBarHeight: seekBarThickness,
      seekBarContainerHeight: seekBarTouchHeight,
      seekBarThumbSize: seekBarThumbDiameter,
    );
    if (!fullscreen) {
      data = data.copyWith(
        seekBarMargin: EdgeInsets.only(
          left: 16,
          right: 16,
          bottom: seekBarBottomMargin(
            lift: seekBarBottomLift,
            viewPaddingBottom: bottomViewPadding,
          ),
        ),
        bottomButtonBarMargin: EdgeInsets.only(
          left: 16,
          right: bottomButtonBarRightMargin,
          bottom: bottomButtonBarBottomMargin(bottomViewPadding),
        ),
      );
    }
    if (!widget.live) {
      data = data.copyWith(
        primaryButtonBar: _recordedPrimaryButtonBar(
          playIconSize: fullscreen ? 56.0 : 48.0,
        ),
      );
    }
    if (widget.live) {
      data = data.copyWith(bottomButtonBar: _liveMaterialBottomButtonBar());
    }
    return data;
  }

  /// The Material bottom row for live viewing: the stock
  /// row — position indicator, spacer, fullscreen — with
  /// the programme button ahead of the fullscreen
  /// button, while the viewing offers the programme
  /// actions (user-fork addition, 2026-11-26; see
  /// player_record_policy). The button follows the
  /// programme's reservation state — record, stop,
  /// cancel — and disables while a record, stop, channel
  /// switch or open is in flight, so the row's layout
  /// never changes under the viewer's hand.
  List<Widget> _liveMaterialBottomButtonBar() => [
    const MaterialPositionIndicator(),
    const Spacer(),
    if (_recordOffered)
      _ProgrammeActionButton(
        state: _programmeState,
        onAction: _canActOnProgramme ? _programmeAction : null,
      ),
    const MaterialFullscreenButton(),
  ];

  /// The desktop controls theme with the same seek bar
  /// dimensions (player UI follow-up); the desktop defaults
  /// are one data set for both normal and fullscreen. The
  /// skip buttons join the bottom transport row, which is
  /// where the desktop controls keep theirs.
  MaterialDesktopVideoControlsThemeData _desktopControlsTheme() {
    var data = kDefaultMaterialDesktopVideoControlsThemeData.copyWith(
      seekBarHeight: seekBarThickness,
      seekBarContainerHeight: seekBarTouchHeight,
      seekBarThumbSize: seekBarThumbDiameter,
    );
    if (!widget.live) {
      data = data.copyWith(bottomButtonBar: _recordedDesktopButtonBar());
    }
    if (widget.live) {
      data = data.copyWith(bottomButtonBar: _liveDesktopButtonBar());
    }
    return data;
  }

  /// The desktop bottom row for live viewing: the stock
  /// row with the programme button after the position
  /// indicator, where the recorded row puts its own
  /// additions (user-fork addition, 2026-11-26).
  List<Widget> _liveDesktopButtonBar() => [
    const MaterialDesktopSkipPreviousButton(),
    const MaterialDesktopPlayOrPauseButton(),
    const MaterialDesktopSkipNextButton(),
    const MaterialDesktopVolumeButton(),
    const MaterialDesktopPositionIndicator(),
    if (_recordOffered)
      _ProgrammeActionButton(
        state: _programmeState,
        onAction: _canActOnProgramme ? _programmeAction : null,
        iconSize: 28,
      ),
    const Spacer(),
    const MaterialDesktopFullscreenButton(),
  ];

  /// The Material transport row for recordings: media_kit's
  /// stock row with a ±10 s skip button flanking the
  /// play/pause button on each side (player UI follow-up),
  /// and — when the title has chapter points — a chapter
  /// button outside each skip button (plan 112).
  List<Widget> _recordedPrimaryButtonBar({required double playIconSize}) => [
    const Spacer(flex: 2),
    const MaterialSkipPreviousButton(),
    const Spacer(),
    if (_chapters.isNotEmpty) ...[
      _ChapterSkipButton(
        seekable: _seekable,
        forward: false,
        onSeek: () => _seekToChapter(forward: false),
      ),
      const Spacer(),
    ],
    _SkipSeekButton(
      seekable: _seekable,
      offset: -skipSeekStep,
      onSkip: _skipSeek,
    ),
    const Spacer(),
    MaterialPlayOrPauseButton(iconSize: playIconSize),
    const Spacer(),
    _SkipSeekButton(
      seekable: _seekable,
      offset: skipSeekStep,
      onSkip: _skipSeek,
    ),
    if (_chapters.isNotEmpty) ...[
      const Spacer(),
      _ChapterSkipButton(
        seekable: _seekable,
        forward: true,
        onSeek: () => _seekToChapter(forward: true),
      ),
    ],
    const Spacer(),
    const MaterialSkipNextButton(),
    const Spacer(flex: 2),
  ];

  /// The desktop bottom row for recordings: the stock row
  /// with the ±10 s skip buttons after the skip-next button
  /// (player UI follow-up) and, when the title has chapter
  /// points, the chapter buttons after them (plan 112).
  List<Widget> _recordedDesktopButtonBar() => [
    const MaterialDesktopSkipPreviousButton(),
    const MaterialDesktopPlayOrPauseButton(),
    const MaterialDesktopSkipNextButton(),
    _SkipSeekButton(
      seekable: _seekable,
      offset: -skipSeekStep,
      onSkip: _skipSeek,
      iconSize: 28,
    ),
    _SkipSeekButton(
      seekable: _seekable,
      offset: skipSeekStep,
      onSkip: _skipSeek,
      iconSize: 28,
    ),
    if (_chapters.isNotEmpty) ...[
      _ChapterSkipButton(
        seekable: _seekable,
        forward: false,
        onSeek: () => _seekToChapter(forward: false),
        iconSize: 28,
      ),
      _ChapterSkipButton(
        seekable: _seekable,
        forward: true,
        onSeek: () => _seekToChapter(forward: true),
        iconSize: 28,
      ),
    ],
    const MaterialDesktopVolumeButton(),
    const MaterialDesktopPositionIndicator(),
    const Spacer(),
    const MaterialDesktopFullscreenButton(),
  ];

  /// The video controls with the chapter ticks overlaid
  /// on the seek bar (plan 112): the stock adaptive
  /// controls, plus the ticks layer aligned to their
  /// seek bar. Only built while the title has chapter
  /// points — the plain adaptive controls serve live
  /// viewing and chapterless recordings, exactly as
  /// before.
  Widget _controlsWithChapterTicks(VideoState state) {
    return Stack(
      children: [
        AdaptiveVideoControls(state),
        Positioned.fill(
          child: _ChapterTicksOverlay(player: _player, chapters: _chapters),
        ),
      ],
    );
  }

  /// The TV variant's video controls (plan 147): the
  /// remote-driven bar from player_tv_controls.dart, fed
  /// with this screen's player streams and seek actions.
  /// The chapter ticks the standard variant overlays on
  /// the stock seek bar are drawn by the TV seek bar
  /// itself, so no overlay joins it here.
  ///
  /// Playback on the TV variant opens fullscreen on its
  /// own (owner request 2026-11-28): the first time these
  /// controls are built, a post-frame toggle is asked for
  /// under player_tv_controls_policy's decision, so the
  /// viewer lands in the picture instead of on a page
  /// around it.
  Widget _tvControls(VideoState state) {
    if (shouldAutoEnterFullscreen(
      tvVariant: _tvVariant,
      alreadyFullscreen: state.isFullscreen(),
      alreadyRequested: _autoFullscreenRequested,
    )) {
      _autoFullscreenRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !state.isFullscreen()) {
          state.toggleFullscreen();
        }
      });
    }
    return TvVideoControls(
      playingStream: _player.stream.playing,
      positionStream: _player.stream.position,
      durationStream: _player.stream.duration,
      initialPlaying: _player.state.playing,
      initialPosition: _player.state.position,
      initialDuration: _player.state.duration,
      seekable: _seekable,
      live: widget.live,
      chapters: _chapters,
      onTogglePlayPause: () => _player.playOrPause(),
      onPlay: () => _player.play(),
      onPause: () => _player.pause(),
      onSkip: _skipSeek,
      onChapterSeek: (forward) => _seekToChapter(forward: forward),
      onSeek: _seekToPosition,
      onToggleFullscreen: () => state.toggleFullscreen(),
      isFullscreen: () => state.isFullscreen(),
      title: _canZap ? widget.zapTargets![_zapIndex].name : _displayTitle,
      onProgrammeAction: _recordOffered ? _programmeAction : null,
      programmeState: _programmeState,
      playbackRate: _playbackRate,
      onSelectPlaybackRate: _selectPlaybackRate,
    );
  }

  /// The position leaving this screen reports to the unit,
  /// or null when nothing is to be reported (plan 102; the
  /// terms are player_resume_policy's). Decided from this
  /// state's own fields — deliberately nothing through ref:
  /// dispose runs while the widget is deactivating, where
  /// Riverpod 3 forbids ref (plan 104).
  Duration? _resumePositionToReport() {
    if (_resumeSink == null) return null;
    return resumePositionToReport(
      started: _playing,
      completed: _completed,
      position: _lastPosition,
    );
  }

  /// Sends the resume report (plan 102) as the last teardown
  /// step: the player's stop is already under way, and
  /// nothing about leaving waits on the report landing. The
  /// sink invocation sits inside the try because the sink
  /// resolves the unit's services through the caller's ref
  /// before its future exists — a synchronous throw there is
  /// a failed report, not a failed teardown (plan 104).
  void _reportResumePosition(Duration position) {
    final sink = _resumeSink;
    if (sink == null) return;
    _diag(
      DiagCategory.playback,
      'player: reporting the resume position '
      '${position.inSeconds}s to the unit (plan 102)',
    );
    try {
      unawaited(
        sink(position).then(
          (_) {},
          onError: (Object e) {
            _diag(
              DiagCategory.playback,
              'player: resume position report failed: $e',
            );
          },
        ),
      );
    } catch (e) {
      _diag(DiagCategory.playback, 'player: resume position report failed: $e');
    }
  }

  /// Stops the player and then disposes it (plan 104): the
  /// explicit stop silences mpv first, and the dispose runs
  /// even when the stop fails — media_kit's own dispose also
  /// stops internally, but leaving must not depend on a
  /// single call landing.
  Future<void> _stopAndDisposePlayer() async {
    try {
      await _player.stop();
    } catch (e) {
      _diag(DiagCategory.playback, 'player: stop on leaving failed: $e');
    }
    try {
      await _player.dispose();
    } catch (e) {
      _diag(DiagCategory.playback, 'player: dispose on leaving failed: $e');
    }
  }

  /// Stops the playback session (plan 104): closes the
  /// loopback proxy and the DTCP session behind it. A
  /// failure is logged inside and dropped; the session's
  /// stop can never hold up the rest of the teardown.
  Future<void> _stopSession() async {
    try {
      await _session.stop();
    } catch (e) {
      _diag(
        DiagCategory.playback,
        'player: session stop on leaving failed: $e',
      );
    }
  }

  @override
  void dispose() {
    if (_canZap) {
      services.HardwareKeyboard.instance.removeHandler(_onZapKeyEvent);
    }
    // What leaving reports to the unit is decided first,
    // from plain fields, before anything is torn down
    // (plan 104).
    final resumePosition = _resumePositionToReport();
    // Every step runs unconditionally (plan 104; see
    // player_teardown_policy): a failure in one is logged
    // and dropped, so the rest — above all the player's
    // stop — always run, whichever exit path got here.
    runTeardownSteps(
      [
        (name: 'watchdog', run: () => _watchdog?.cancel()),
        (name: 'stall timer', run: () => _stallTimer?.cancel()),
        (
          name: 'programme timer',
          run: () => _liveProgrammeTimer?.cancel(),
        ),
        (name: 'long-press timer', run: () => _zapLongPressTimer?.cancel()),
        (name: 'wakelock', run: () => _wakelockSession.release()),
        (
          name: 'subscriptions',
          run: () {
            for (final subscription in _subscriptions) {
              subscription.cancel();
            }
          },
        ),
        (name: 'player', run: () => unawaited(_stopAndDisposePlayer())),
        (name: 'session', run: () => unawaited(_stopSession())),
        if (resumePosition != null)
          (
            name: 'resume report',
            run: () => _reportResumePosition(resumePosition),
          ),
      ],
      onFailure: (name, error) {
        _diag(
          DiagCategory.playback,
          'player: leaving: the $name step failed: $error',
        );
      },
    );
    super.dispose();
  }

  /// The header while channel movement is offered
  /// (owner request, 2026-11-23): the previous channel on
  /// the left, the channel being watched in the centre and
  /// the next channel on the right; tapping a side moves
  /// to that channel. Each name ellipsizes inside its
  /// third of the bar, so a long channel name never pushes
  /// the others out, and the centre keeps the title's
  /// usual style and place.
  Widget _buildZapTitle(BuildContext context) {
    final targets = widget.zapTargets!;
    final count = targets.length;
    final prevIndex = zapIndexAfter(
      current: _zapIndex,
      delta: -1,
      count: count,
    );
    final nextIndex = zapIndexAfter(current: _zapIndex, delta: 1, count: count);
    final theme = Theme.of(context);
    final sideStyle = theme.textTheme.titleMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    Widget side(int index, {required bool previous}) {
      return InkWell(
        onTap: _zapping ? null : () => _zapTo(index),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: previous
                ? MainAxisAlignment.start
                : MainAxisAlignment.end,
            children: [
              if (previous) const Icon(Icons.chevron_left, size: 20),
              Flexible(
                child: Text(
                  targets[index].name,
                  style: sideStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: previous ? TextAlign.left : TextAlign.right,
                ),
              ),
              if (!previous) const Icon(Icons.chevron_right, size: 20),
            ],
          ),
        ),
      );
    }

    return Row(
      children: [
        Expanded(child: side(prevIndex, previous: true)),
        Expanded(
          child: Text(
            targets[_zapIndex].name,
            style: theme.textTheme.titleLarge,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
        Expanded(child: side(nextIndex, previous: false)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // The device's bottom view padding — the home
    // indicator's area on iPhone / iPad, the gesture
    // bar's on Android, zero where the system keeps the
    // window clear. The non-fullscreen controls' bottom
    // margins grow by it (plan 105, see
    // player_safe_area_policy). viewPadding, not
    // padding: it reports the raw inset whether or not
    // an ancestor has consumed the padding form.
    final bottomViewPadding = MediaQuery.viewPaddingOf(context).bottom;
    final showListPanel = _listPanelVisible && (_canZap || _canSwitchRecords);
    // The portrait live layout (user-fork addition,
    // 2026-12-03; see player_portrait_policy): an
    // Android phone held upright gives the picture a
    // 16:9 stage and the room below to the portrait
    // panel. Read at build time, so a rotation follows
    // on its own. The list panel keeps the body it
    // already has (the list is the room below there),
    // and the start error keeps its full-body message.
    final portraitLive =
        usePortraitLiveLayout(
          live: widget.live,
          tvVariant: _tvVariant,
          isAndroid: Platform.isAndroid,
          portrait: MediaQuery.orientationOf(context) == Orientation.portrait,
        ) &&
        _error == null;
    // Picture-in-picture (user-fork addition,
    // 2026-12-03): while the activity floats as the PiP
    // window, the screen is the picture alone — no app
    // bar, no panels — and coming back restores the
    // layout the gate below computes. The platform
    // reports the mode over the PiP bridge; the state
    // lives in inPictureInPictureProvider (see
    // app/picture_in_picture.dart).
    final inPictureInPicture = ref.watch(inPictureInPictureProvider);
    // The all-channel programme strip (user-fork
    // addition, 2026-12-03; see
    // player_channel_strip_policy): overlaid on the
    // picture while the controls are up, on the terms
    // the policy states — never beside the standing
    // channel panel, never in the PiP window, never
    // under the interruption banner, and not on the TV
    // variant, whose remote-driven controls keep their
    // own channel movement.
    final showChannelStrip = useChannelStrip(
      canZap: _canZap,
      tvVariant: _tvVariant,
      listPanelShown: showListPanel,
      inPictureInPicture: inPictureInPicture,
      interrupted: _interrupted,
    );
    return Scaffold(
      appBar: inPictureInPicture ? null : AppBar(
        title: _canZap ? _buildZapTitle(context) : Text(_displayTitle),
        actions: [
          if (_canZap || _canSwitchRecords)
            IconButton(
              tooltip: _canZap ? 'チャンネル一覧' : 'タイトル一覧',
              icon: Icon(
                _listPanelVisible
                    ? Icons.view_sidebar
                    : Icons.view_sidebar_outlined,
              ),
              onPressed: () =>
                  setState(() => _listPanelVisible = !_listPanelVisible),
            ),
          if (canChangePlaybackSpeed(live: widget.live))
            PopupMenuButton<double>(
              tooltip: '再生速度',
              initialValue: _playbackRate,
              onSelected: _selectPlaybackRate,
              itemBuilder: (context) => [
                for (final rate in playbackSpeeds)
                  CheckedPopupMenuItem<double>(
                    value: rate,
                    checked: rate == _playbackRate,
                    child: Text(playbackSpeedLabel(rate)),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.speed),
                    if (_playbackRate != 1.0) ...[
                      const SizedBox(width: 4),
                      Text(playbackSpeedLabel(_playbackRate)),
                    ],
                  ],
                ),
              ),
            ),
          if (canSwitchAudio(_realAudioTracks.length))
            PopupMenuButton<int>(
              tooltip: '音声',
              icon: const Icon(Icons.audiotrack),
              initialValue: _selectedAudioIndex,
              onSelected: _selectAudioTrack,
              itemBuilder: (context) => [
                for (var i = 0; i < _realAudioTracks.length; i++)
                  CheckedPopupMenuItem<int>(
                    value: i,
                    checked: i == _selectedAudioIndex,
                    child: Text(audioTrackLabel(i)),
                  ),
              ],
            ),
          if (canToggleSubtitles(_realSubtitleTracks.length))
            IconButton(
              tooltip: '字幕',
              icon: Icon(
                _subtitlesOn ? Icons.closed_caption : Icons.closed_caption_off,
              ),
              onPressed: _toggleSubtitles,
            ),
        ],
      ),
      body: inPictureInPicture
          ? _buildViewingArea(bottomViewPadding)
          : showListPanel
          ? _bodyWithPanel(
              _buildViewingArea(
                bottomViewPadding,
                showChannelStrip: showChannelStrip,
              ),
              _canZap ? _buildChannelPanel() : _buildRecordPanel(),
            )
          : portraitLive
          ? _buildPortraitBody(
              bottomViewPadding,
              showChannelStrip: showChannelStrip,
            )
          : _buildViewingArea(
              bottomViewPadding,
              showChannelStrip: showChannelStrip,
            ),
    );
  }

  /// The portrait live layout's body (user-fork
  /// addition, 2026-12-03): the viewing area on a 16:9
  /// stage at the top — the same area, pointer listener
  /// and all, so the right-click / long-press channel
  /// menu keeps working — and the portrait panel in the
  /// room below it. The panel's buttons are this
  /// screen's own actions and state, handed over as
  /// values and callbacks (see player_portrait_panel).
  Widget _buildPortraitBody(
    double bottomViewPadding, {
    required bool showChannelStrip,
  }) {
    final targets = widget.zapTargets;
    final zapTarget =
        targets != null && _zapIndex >= 0 && _zapIndex < targets.length
        ? targets[_zapIndex]
        : null;
    // The portrait panel's cast offer, on the detail
    // screens' standing terms (see remote_cast_screen):
    // the sender runs here, a TV is registered, and the
    // channel being watched carries the broadcast triple
    // the play-live command names it by. Judged at build
    // time from the zap target the viewer stands on, so
    // the offer — and the command a press sends — follows
    // a zap to the new channel.
    final castCommand = _portraitCastCommand(zapTarget);
    final castOffered =
        castCommand != null &&
        ref.watch(remoteCastSenderEnabledProvider) &&
        ref.watch(remoteCastTargetProvider) != null;
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: _buildViewingArea(
            bottomViewPadding,
            showChannelStrip: showChannelStrip,
          ),
        ),
        Expanded(
          child: PlayerPortraitPanel(
            reg: widget.zapReg,
            channelName: zapTarget?.name ?? _displayTitle,
            broadcastingType: zapTarget?.broadcastingType,
            serviceId: zapTarget?.serviceId,
            channelNumber: null,
            programme: _liveProgramme,
            playingStream: _player.stream.playing,
            initialPlaying: _playingNow,
            bufferStream: _player.stream.buffer,
            initialBuffer: _player.state.buffer,
            volumeStream: _player.stream.volume,
            initialVolume: _player.state.volume,
            onTogglePlayPause: () => _player.playOrPause(),
            onVolumeChanged: _setPortraitVolume,
            subtitlesOn: _subtitlesOn,
            subtitlesEnabled: canToggleSubtitles(_realSubtitleTracks.length),
            onToggleSubtitles: _toggleSubtitles,
            audioTrackCount: _realAudioTracks.length,
            selectedAudioIndex: _selectedAudioIndex,
            onSelectAudio: _selectAudioTrack,
            onFullscreen: _enterPortraitFullscreen,
            pipSupported: _pipSupported,
            onEnterPictureInPicture: _enterPictureInPicture,
            castOffered: castOffered,
            onCastToTv: castCommand == null
                ? null
                : () => _sendPortraitCast(castCommand),
            recordOffered: _recordOffered,
            recordState: _programmeState,
            onRecordAction: _canActOnProgramme ? _programmeAction : null,
          ),
        ),
      ],
    );
  }

  /// The portrait panel's fullscreen button (user-fork
  /// addition, 2026-12-03): enters the video's own
  /// fullscreen through its state key — the same
  /// fullscreen the controls' button enters. No state
  /// at hand (the video not built yet) simply does
  /// nothing.
  void _enterPortraitFullscreen() {
    final state = _videoStateKey.currentState;
    if (state == null) return;
    unawaited(state.enterFullscreen());
  }

  /// The PiP support query (user-fork addition,
  /// 2026-12-03): asked of the platform bridge once at
  /// open, on the standard Android edition only (see
  /// initState). A bridge failure — a native build that
  /// predates the channel — is logged and reads as
  /// unsupported: the portrait panel simply stands
  /// without its PinP button, the layout it had before
  /// PiP existed.
  Future<void> _resolvePipSupport() async {
    var supported = false;
    try {
      supported = await ref
          .read(pictureInPictureGuardProvider)
          .isSupported();
    } catch (e) {
      _diag(DiagCategory.playback, 'player: pip support query failed: $e');
    }
    if (mounted && supported != _pipSupported) {
      setState(() => _pipSupported = supported);
    }
  }

  /// The portrait panel's PinP button (user-fork
  /// addition, 2026-12-03): asks the platform to shrink
  /// the activity into the PiP window. The outcome is
  /// logged either way — the mode itself arrives through
  /// the bridge's report and minimises this screen (see
  /// build) — so a request the platform ignored never
  /// reads as success in the record.
  Future<void> _enterPictureInPicture() async {
    final accepted = await ref
        .read(inPictureInPictureProvider.notifier)
        .enter();
    _diag(DiagCategory.playback, 'player: pip enter accepted=$accepted');
  }

  /// The play-live command the portrait panel's TVで再生
  /// button sends for [zapTarget] (user-fork addition,
  /// 2026-12-03): the channel named by its broadcast
  /// triple, on the unit the viewing belongs to — the
  /// same command the channel detail's TVで再生 builds
  /// for the same channel. Rebuilt at every build from
  /// the target the viewer stands on, so a press after a
  /// zap sends the channel on screen, never the one
  /// before it. Null where the viewing cannot name its
  /// channel to the TV: no unit, no zap target (a band
  /// with a single playable channel carries none), or a
  /// channel without its full triple.
  RemoteCastCommand? _portraitCastCommand(PlayerZapTarget? zapTarget) {
    final reg = widget.zapReg;
    final networkId = zapTarget?.networkId;
    final transportStreamId = zapTarget?.transportStreamId;
    final serviceId = zapTarget?.serviceId;
    if (reg == null ||
        networkId == null ||
        transportStreamId == null ||
        serviceId == null) {
      return null;
    }
    return RemoteCastCommand.playLive(
      unitHost: reg.host,
      networkId: networkId,
      transportStreamId: transportStreamId,
      serviceId: serviceId,
    );
  }

  /// The portrait panel's TVで再生 press (user-fork
  /// addition, 2026-12-03): the standing shared send —
  /// the registered TV is read there, the outcome is
  /// reported by its snack there — so the panel's button
  /// behaves exactly as the detail screens' button,
  /// unregistered TV and all (see remote_cast_screen).
  Future<void> _sendPortraitCast(RemoteCastCommand command) =>
      sendRemoteCastCommand(context, ref, command);

  /// The portrait panel's volume slider (user-fork
  /// addition, 2026-12-03): an absolute set, the
  /// built-in controls' semantics. A failure is logged
  /// and dropped — a slider drag must not fail the
  /// viewing.
  Future<void> _setPortraitVolume(double volume) async {
    try {
      await _player.setVolume(volume);
    } catch (e) {
      _diag(DiagCategory.playback, 'player: volume set failed: $e');
    }
  }

  /// The viewing area: the picture (or the start
  /// error) under the observing pointer listener of
  /// the right-click / long-press channel list. Kept
  /// as one piece so the channel panel layout can sit
  /// beside it without touching what it does.
  ///
  /// [showChannelStrip] overlays the all-channel
  /// programme strip on the picture (user-fork
  /// addition, 2026-12-03): the band's channels as
  /// cards while the controls are up, a card tap
  /// running this screen's own [_zapTo] (see
  /// player_channel_strip). The gate is judged in
  /// build (see [useChannelStrip]); the start error
  /// keeps the area to its message either way.
  Widget _buildViewingArea(
    double bottomViewPadding, {
    bool showChannelStrip = false,
  }) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPlayerPointerDown,
      onPointerMove: _onPlayerPointerMove,
      onPointerUp: _onPlayerPointerEnd,
      onPointerCancel: _onPlayerPointerEnd,
      child: _error != null
          ? Center(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('再生を開始できませんでした。', textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      const Text(
                        'nasne との接続やネットワークの状態を確認して、'
                        'もう一度お試しください。',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      // The raw player error (an mpv message, or
                      // this screen's own timeout wording) is
                      // diagnostic text, not something a viewer
                      // can act on: it sits behind the detail
                      // expander (plan 86, plan 85 item 9), and
                      // is in the diagnostic log as well.
                      ExpansionTile(
                        title: const Text('詳細'),
                        children: [
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            )
          : Stack(
              children: [
                MaterialVideoControlsTheme(
                  normal: _materialControlsTheme(
                    fullscreen: false,
                    bottomViewPadding: bottomViewPadding,
                  ),
                  fullscreen: _materialControlsTheme(fullscreen: true),
                  child: MaterialDesktopVideoControlsTheme(
                    normal: _desktopControlsTheme(),
                    fullscreen: _desktopControlsTheme(),
                    child: Video(
                      key: _videoStateKey,
                      controller: _videoController,
                      // The stock adaptive controls, with
                      // the chapter ticks overlaid while
                      // the title has points (plan 112). The
                      // TV variant builds its own remote-
                      // driven controls instead (plan 147).
                      controls: _tvVariant
                          ? _tvControls
                          : _chapters.isEmpty
                          ? AdaptiveVideoControls
                          : _controlsWithChapterTicks,
                    ),
                  ),
                ),
                if (showChannelStrip)
                  Positioned.fill(
                    child: PlayerChannelStripOverlay(
                      reg: widget.zapReg,
                      channels: _stripChannels,
                      currentIndex: _zapIndex,
                      enabled: !_zapping,
                      onSelect: _zapTo,
                    ),
                  ),
                if (_interrupted) _buildInterruptionBanner(),
                if (_nextEpisodeCardShown && !_interrupted)
                  _buildNextEpisodeCard(),
              ],
            ),
    );
  }

  /// The two-pane watching layout (user-fork
  /// addition, 2026-11-26): the list — the band's
  /// channels at live viewing, the recorded titles at
  /// a recording — stays on screen while the picture
  /// plays, the way the desktop clients lay it out,
  /// instead of the picture taking the whole screen
  /// and the list living behind a menu. Landscape puts
  /// the list on the left and the picture on the right;
  /// portrait keeps the picture on a 16:9 stage at the
  /// top and gives the list the room below it. Hiding
  /// the panel (the app-bar toggle) returns the body to
  /// the viewing area alone, and the controls'
  /// fullscreen is untouched either way — it shows
  /// the picture only, as before.
  Widget _bodyWithPanel(Widget viewingArea, Widget panel) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= constraints.maxHeight) {
          return Row(
            children: [
              SizedBox(width: 280, child: panel),
              const VerticalDivider(width: 1, thickness: 1),
              Expanded(child: viewingArea),
            ],
          );
        }
        return Column(
          children: [
            AspectRatio(aspectRatio: 16 / 9, child: viewingArea),
            const Divider(height: 1, thickness: 1),
            Expanded(child: panel),
          ],
        );
      },
    );
  }

  /// The zap targets in the channel strip's form
  /// (user-fork addition, 2026-12-03): each target's
  /// name, broadcast identity and programme query,
  /// handed to the strip overlay as plain values (see
  /// player_channel_strip). Rebuilt on every build from
  /// the standing targets; the overlay tells a real
  /// change from a rebuild by the values themselves.
  List<PlayerStripChannel> get _stripChannels => [
    for (final target in widget.zapTargets ?? const <PlayerZapTarget>[])
      PlayerStripChannel(
        name: target.name,
        broadcastingType: target.broadcastingType,
        serviceId: target.serviceId,
        programmeQuery: target.programme,
      ),
  ];

  /// The band's channels as a standing list: the same
  /// targets, the same current-channel mark and the
  /// same [_zapTo] as the right-click / long-press
  /// menu — the menu is a glance, this is the list
  /// kept at hand while zapping around (see
  /// [PlayerChannelPanel] for the rows themselves).
  Widget _buildChannelPanel() {
    return PlayerChannelPanel(
      reg: widget.zapReg,
      targets: widget.zapTargets!,
      currentIndex: _zapIndex,
      enabled: !_zapping,
      onSelect: _zapTo,
    );
  }

  /// The recorded titles as a standing list (user-fork
  /// addition, 2026-11-26): the channel panel's shape
  /// for recordings — the same targets in the recorded
  /// list's order, the playing title carrying the
  /// check, and a tap switching playback through
  /// [_switchToRecord]. It stays live on the start
  /// error, like the channel panel, so a title whose
  /// start failed can be left from here too.
  Widget _buildRecordPanel() {
    final targets = widget.recordTargets!;
    return ListView.builder(
      itemCount: targets.length,
      itemBuilder: (context, i) {
        final current = i == _recordIndex;
        return ListTile(
          selected: current,
          leading: Icon(current ? Icons.check : Icons.movie_outlined),
          title: Text(
            targets[i].name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: _zapping ? null : () => _switchToRecord(i),
        );
      },
    );
  }

  /// The interruption notice (plan 80): shown over the
  /// frozen frame when playback that had started dies
  /// mid-stream. Resume re-establishes the stream in place
  /// (see [_resume]); the close button dismisses the notice
  /// and leaves the stopped frame as it is.
  Widget _buildInterruptionBanner() {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        color: Colors.black87,
        // The banner's buttons sit at the screen's bottom
        // edge like the controls do, so its bottom padding
        // clears the gesture area the same way (plan 105,
        // see player_safe_area_policy).
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          10 + bottomGestureInset(MediaQuery.viewPaddingOf(context).bottom),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '再生が中断されました',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (_interruptDetail != null)
                    Text(
                      _interruptDetail!,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(onPressed: _resume, child: const Text('再開')),
            IconButton(
              tooltip: '閉じる',
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: () => setState(() => _interrupted = false),
            ),
          ],
        ),
      ),
    );
  }

  /// The next-episode card (user-fork addition): shown
  /// over the picture in the last seconds of a
  /// recording whose next episode is among the
  /// recordings (see player_next_episode_policy). It
  /// names the episode that starts when this one
  /// completes; closing it calls this title's
  /// auto-play off (see _dismissNextEpisodeCard). It
  /// floats above the controls' bottom bar rather
  /// than taking the interruption banner's full-width
  /// strip: it is an announcement, not a state the
  /// viewer must answer, and the picture's last
  /// seconds stay mostly visible under it.
  Widget _buildNextEpisodeCard() {
    final next = _nextEpisodeIndex;
    if (next == null) return const SizedBox.shrink();
    return Positioned(
      right: 16,
      bottom: 96,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(8),
        ),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.skip_next, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '次話',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    widget.recordTargets![next].name,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '閉じる',
              icon: const Icon(Icons.close, color: Colors.white, size: 20),
              onPressed: _dismissNextEpisodeCard,
            ),
          ],
        ),
      ),
    );
  }
}

/// The programme button in the live controls' button
/// bars (user-fork addition, 2026-11-26): one button
/// whose face follows the watched programme's
/// reservation state — the record dot while the
/// programme has no reservation, a stop mark while it
/// is recording, a cancel mark while its reservation is
/// still ahead (see player_record_policy for the labels
/// and icons, shared with the TV controls). Like the
/// neighbouring custom buttons it is white while enabled
/// and dims disabled — the player hands it a null
/// callback while a record, stop, channel switch or
/// open is in flight.
class _ProgrammeActionButton extends StatelessWidget {
  const _ProgrammeActionButton({
    required this.state,
    required this.onAction,
    this.iconSize = 24,
  });

  /// The state the button's face follows.
  final LiveProgrammeReservationState state;

  /// Invoked when the button is tapped; null disables
  /// the button.
  final VoidCallback? onAction;

  /// Icon size: 24 in the Material bottom row, matching
  /// its stock buttons; the desktop row passes its own
  /// 28.
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: liveProgrammeActionLabel(state),
      iconSize: iconSize,
      color: Colors.white,
      onPressed: onAction,
      icon: Icon(liveProgrammeActionIcon(state)),
    );
  }
}

/// A ±10-second skip button for the video controls' button
/// bars (player UI follow-up). Follows the seekable signal
/// the player screen observes from mpv: enabled — and white,
/// like the neighbouring transport buttons — while the
/// stream is seekable, and a disabled, dimmed button while
/// it is not, so an unseekable stream shows its state
/// instead of inviting a seek that would be refused.
class _SkipSeekButton extends StatelessWidget {
  const _SkipSeekButton({
    required this.seekable,
    required this.offset,
    required this.onSkip,
    this.iconSize = 36,
  });

  /// The observed seekable signal (see _PlayerScreenState).
  final ValueListenable<bool> seekable;

  /// How far this button seeks: −[skipSeekStep] or
  /// +[skipSeekStep]; the sign also picks the icon.
  final Duration offset;

  /// Invoked with [offset] when the button is tapped.
  final void Function(Duration offset) onSkip;

  /// Icon size: 36 in the Material transport row, matching
  /// its larger centre buttons; the desktop row passes its
  /// own 28.
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final forward = offset > Duration.zero;
    return ValueListenableBuilder<bool>(
      valueListenable: seekable,
      builder: (context, canSeek, _) => IconButton(
        tooltip: forward ? '10秒スキップ' : '10秒戻し',
        iconSize: iconSize,
        color: Colors.white,
        onPressed: canSeek ? () => onSkip(offset) : null,
        icon: Icon(forward ? Icons.forward_10 : Icons.replay_10),
      ),
    );
  }
}

/// A chapter skip button for the video controls' button
/// bars (plan 112): seeks to the adjacent chapter point
/// (see player_chapter_policy for which point that is).
/// Like the ±10 s skip buttons it follows the seekable
/// signal — enabled and white while the stream is
/// seekable, disabled and dimmed while it is not — and
/// the bars only include it when the title has chapter
/// points at all.
class _ChapterSkipButton extends StatelessWidget {
  const _ChapterSkipButton({
    required this.seekable,
    required this.forward,
    required this.onSeek,
    this.iconSize = 36,
  });

  /// The observed seekable signal (see _PlayerScreenState).
  final ValueListenable<bool> seekable;

  /// True for the next-chapter button, false for the
  /// previous-chapter one; also picks the icon.
  final bool forward;

  /// Invoked when the button is tapped.
  final VoidCallback onSeek;

  /// Icon size, matching the neighbouring transport
  /// buttons (see _SkipSeekButton).
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: seekable,
      builder: (context, canSeek, _) => IconButton(
        tooltip: forward ? '次のチャプター' : '前のチャプター',
        iconSize: iconSize,
        color: Colors.white,
        onPressed: canSeek ? onSeek : null,
        icon: Icon(forward ? Icons.fast_forward : Icons.fast_rewind),
      ),
    );
  }
}

/// The chapter ticks on the seek bar (plan 112): one
/// mark per chapter point, drawn over the stock seek
/// bar's line.
///
/// media_kit's controls expose neither a slot in their
/// seek bar nor their own visibility, so two alignments
/// are maintained here, both best-effort:
///
/// - Geometry: the line's extent and centre are
///   computed from the effective controls theme — the
///   same values the controls lay the bar out with —
///   via player_chapter_policy, so the ticks follow
///   the app's theming (including the safe-area lift
///   of plan 105, which reaches the ticks through the
///   theme's seek bar margin, and the fullscreen
///   safe-area padding the controls substitute).
/// - Visibility: the stock controls show on
///   interaction and fade after their hover duration.
///   This overlay mirrors that from the pointer
///   activity it can observe through a translucent
///   listener, fading on the same duration. The one
///   divergence the mirror cannot see is a tap meant
///   to hide the controls: the ticks then stay for
///   the remainder of the hover duration.
class _ChapterTicksOverlay extends StatefulWidget {
  const _ChapterTicksOverlay({required this.player, required this.chapters});

  final Player player;

  /// The title's chapter points (see
  /// _PlayerScreenState._chapters).
  final List<Duration> chapters;

  @override
  State<_ChapterTicksOverlay> createState() => _ChapterTicksOverlayState();
}

class _ChapterTicksOverlayState extends State<_ChapterTicksOverlay> {
  bool _visible = false;
  Timer? _hideTimer;
  StreamSubscription<Duration>? _durationSubscription;
  Duration _duration = Duration.zero;

  /// The hover duration of the controls theme resolved
  /// by the latest build; the hide timer mirrors it.
  Duration _hoverDuration = const Duration(seconds: 3);

  @override
  void initState() {
    super.initState();
    _duration = widget.player.state.duration;
    _durationSubscription = widget.player.stream.duration.listen((duration) {
      if (mounted && duration != _duration) {
        setState(() => _duration = duration);
      }
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _durationSubscription?.cancel();
    super.dispose();
  }

  /// Notes an interaction: the ticks show, and the
  /// hide timer restarts — the mirror of the stock
  /// controls' show-and-fade (see the class comment).
  void _poke() {
    if (!_visible) setState(() => _visible = true);
    _hideTimer?.cancel();
    _hideTimer = Timer(_hoverDuration, () {
      if (mounted) setState(() => _visible = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final fractions = chapterTickFractions(
      chapters: widget.chapters,
      duration: _duration,
    );
    if (fractions.isEmpty) return const SizedBox.expand();
    final platform = Theme.of(context).platform;
    final fullscreen = isFullscreen(context);
    final themePadding = fullscreen
        ? MediaQuery.of(context).padding
        : EdgeInsets.zero;
    // The line's geometry depends on the video area's
    // size, which the layout constraints give (the
    // overlay fills the controls' stack).
    ({double left, double right, double centerY}) lineFor(Size area) {
      if (platform == TargetPlatform.android ||
          platform == TargetPlatform.iOS) {
        final themeWidget = MaterialVideoControlsTheme.maybeOf(context);
        final data = fullscreen
            ? (themeWidget?.fullscreen ??
                  kDefaultMaterialVideoControlsThemeDataFullscreen)
            : (themeWidget?.normal ?? kDefaultMaterialVideoControlsThemeData);
        _hoverDuration = data.controlsHoverDuration;
        return materialChapterSeekBarLine(
          areaWidth: area.width,
          areaHeight: area.height,
          columnPadding: data.padding ?? themePadding,
          seekBarMargin: data.seekBarMargin,
          seekBarHeight: data.seekBarHeight,
        );
      }
      final themeWidget = MaterialDesktopVideoControlsTheme.maybeOf(context);
      final data = fullscreen
          ? (themeWidget?.fullscreen ??
                kDefaultMaterialDesktopVideoControlsThemeDataFullscreen)
          : (themeWidget?.normal ??
                kDefaultMaterialDesktopVideoControlsThemeData);
      _hoverDuration = data.controlsHoverDuration;
      return desktopChapterSeekBarLine(
        areaWidth: area.width,
        areaHeight: area.height,
        columnPadding: data.padding ?? themePadding,
        seekBarMargin: data.seekBarMargin,
        seekBarContainerHeight: data.seekBarContainerHeight,
        buttonBarExtent:
            data.buttonBarHeight +
            data.bottomButtonBarMargin.top +
            data.bottomButtonBarMargin.bottom,
        seekBarTranslate: data.bottomButtonBar.isNotEmpty
            ? desktopSeekBarTranslateWithButtonBar
            : 0,
      );
    }

    if (platform != TargetPlatform.android &&
        platform != TargetPlatform.iOS &&
        platform != TargetPlatform.macOS &&
        platform != TargetPlatform.windows &&
        platform != TargetPlatform.linux) {
      // No stock seek bar on this platform (the
      // adaptive controls show none), so no ticks.
      return const SizedBox.expand();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final line = lineFor(Size(constraints.maxWidth, constraints.maxHeight));
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _poke(),
          onPointerMove: (_) => _poke(),
          onPointerHover: (_) => _poke(),
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _visible ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 300),
              child: CustomPaint(
                painter: _ChapterTicksPainter(
                  fractions: fractions,
                  left: line.left,
                  right: line.right,
                  centerY: line.centerY,
                ),
                size: Size.infinite,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Paints the chapter ticks: a short vertical mark at
/// each chapter fraction, centred on the seek bar's
/// line (see _ChapterTicksOverlay for how the line is
/// located).
class _ChapterTicksPainter extends CustomPainter {
  const _ChapterTicksPainter({
    required this.fractions,
    required this.left,
    required this.right,
    required this.centerY,
  });

  /// Chapter positions as fractions of the duration.
  final List<double> fractions;

  /// The seek bar line's horizontal extent and
  /// vertical centre, in the overlay's coordinates.
  final double left;
  final double right;
  final double centerY;

  /// Tick dimensions: taller than the 4 px line so
  /// the marks read as its divisions, narrow enough
  /// not to be mistaken for the thumb.
  static const double tickHeight = 12;
  static const double tickWidth = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final width = right - left;
    if (width <= 0) return;
    final paint = Paint()..color = const Color(0xE6FFFFFF);
    for (final fraction in fractions) {
      final x = left + width * fraction;
      canvas.drawRect(
        Rect.fromLTWH(
          x - tickWidth / 2,
          centerY - tickHeight / 2,
          tickWidth,
          tickHeight,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ChapterTicksPainter oldDelegate) =>
      !listEquals(oldDelegate.fractions, fractions) ||
      oldDelegate.left != left ||
      oldDelegate.right != right ||
      oldDelegate.centerY != centerY;
}
