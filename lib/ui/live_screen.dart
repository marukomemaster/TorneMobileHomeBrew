/// Live viewing screen (plan 39): the LiveTuner bands and their
/// channels, each with the programme currently on air, and a
/// detail view that starts viewing through the PlaybackEngine
/// boundary — the same DTCP-IP path as recorded playback, with
/// the plan-33 quality choice. The official torne name of the
/// feature, TV視聴, is the screen's title.
///
/// Plan 95: the bands sit under tabs (地デジ / BS / CS, the
/// guide's wording), one band's channels on screen at a time in
/// large rows, instead of one long list with band headings;
/// the guide's subchannel switch applies to the list as well.
///
/// Ahead of the band tabs sits a ピン留め tab (owner request
/// 2026-11-26, KonomiTV-style): the channels the viewer
/// pinned, across every band, in band order. The pin toggle
/// is on each channel row; the choice and its filter are
/// ui/channel_pins.dart.
///
/// The programme information is the snapshot the DIDL items
/// carried when the list was fetched; the refresh action
/// re-fetches it (a programme boundary does not update an
/// already listed item).
///
/// The player's programme actions work from here (user-fork
/// addition, 2026-11-26): a zap target on any band's channel
/// carries the record / state / stop actions for the
/// programme now on air on that channel, resolved in the
/// programme guide at the moment they run (see
/// ui/player_record_policy.dart). CS joined the covered
/// bands when its guide landed (plan 137).
///
/// In the two-pane layout, a double-click on a channel row
/// starts viewing at once (owner request 2026-11-26),
/// through the same start the detail pane's 視聴 button
/// runs (see startLiveChannelViewing below).
///
/// A right click or a long press opens the channel's menu
/// (owner request 2026-11-29): on a channel row, and on
/// the detail pane itself — the viewer pointed at the
/// detail's 視聴 button expecting the guide tile menu's
/// 視聴 / 録画 to be there too. The menu's shape is the
/// guide tile's (showMenu at the press point, see
/// live_menu_policy.dart for which actions a channel
/// gets): 視聴する runs the surface's own viewing start,
/// and 録画 reserves the programme now on air through
/// the same drive the live player's record action uses,
/// reported in its wording.
///
/// The rows carry the station logo over the channel
/// number at their left edge (owner request 2026-12-02,
/// the official live list's shape), resolved from the
/// channel lists the recorded rows' way; a channel whose
/// band serves no logo shows its number alone in the same
/// fixed-width column. The pair paints on every variant,
/// not only under the torne style (owner report
/// 2026-12-03: the desktop rows showed neither).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/bs_epg_providers.dart';
import '../app/cs_epg_providers.dart';
import '../app/providers.dart';
import '../app/remote_cast_providers.dart';
import '../app/state.dart';
import '../core/core.dart';
import 'channel_pins.dart';
import 'channel_visibility.dart';
import 'epg_subchannel_visibility.dart';
import 'format.dart';
import 'live_menu_policy.dart';
import 'playback_launcher.dart';
import 'player_portrait_policy.dart';
import 'player_record_policy.dart';
import 'player_screen.dart';
import 'remote_cast_screen.dart';
import 'schedules_screen.dart' show twoPaneBreakpoint;
import 'torne_style_policy.dart';
import 'tv_focus.dart';
import 'widgets.dart';

class LiveScreen extends ConsumerStatefulWidget {
  const LiveScreen({super.key});

  @override
  ConsumerState<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends ConsumerState<LiveScreen> {
  String? _selectedId;

  /// Container id of the band whose tab is selected; null
  /// means the first band with channels.
  String? _selectedBandId;

  /// The channel row last tapped in the two-pane layout,
  /// and when (double-click start, owner request
  /// 2026-11-26): a second tap on the same row within the
  /// framework's double-tap window starts viewing at once,
  /// without the detour through the detail pane's 視聴
  /// button. The first tap only selects, exactly as
  /// before — selection never waits to see whether a
  /// second tap follows, so a single click keeps its
  /// timing and feel.
  String? _lastTappedChannelId;
  DateTime? _lastTappedAt;

  /// A viewing start launched from the list is in flight:
  /// a further double-click must not start a second
  /// session while the first is still starting (the
  /// plan-35 hazard the detail's button guards against
  /// with its own flag).
  bool _startingFromList = false;

  void _handleChannelTap(
    RegisteredNasne reg,
    LiveChannel channel,
    bool twoPane,
  ) {
    if (!twoPane) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              LiveChannelDetailPage(reg: reg, channelId: channel.id),
        ),
      );
      return;
    }
    setState(() => _selectedId = channel.id);
    final now = DateTime.now();
    final doubleClicked =
        _lastTappedChannelId == channel.id &&
        _lastTappedAt != null &&
        now.difference(_lastTappedAt!) <= kDoubleTapTimeout;
    if (!doubleClicked) {
      _lastTappedChannelId = channel.id;
      _lastTappedAt = now;
      return;
    }
    _lastTappedChannelId = null;
    _lastTappedAt = null;
    _startViewingFromList(reg, channel);
  }

  /// Starts viewing [channel] from a list double-click:
  /// the detail pane's own start (see
  /// [startLiveChannelViewing]) at the saved playback
  /// quality — the quality the detail pane also starts
  /// from, so the two starts pick the same res.
  Future<void> _startViewingFromList(
    RegisteredNasne reg,
    LiveChannel channel,
  ) async {
    if (_startingFromList) return;
    _startingFromList = true;
    try {
      await startLiveChannelViewing(
        context: context,
        ref: ref,
        reg: reg,
        channel: channel,
        useMobile: ref.read(playbackQualityProvider),
      );
    } finally {
      _startingFromList = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reg = ref.watch(selectedRegistrationProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('TV視聴'),
        actions: [
          if (reg != null)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: '更新',
              onPressed: () => ref.invalidate(liveChannelsProvider(reg)),
            ),
        ],
      ),
      body: reg == null
          ? NoDeviceView(
              onRegister: () =>
                  ref.read(tabIndexProvider.notifier).select(AppTabs.settings),
            )
          : _LiveList(
              reg: reg,
              selectedId: _selectedId,
              selectedBandId: _selectedBandId,
              onSelectBand: (bandId) =>
                  setState(() => _selectedBandId = bandId),
              onSelect: (channel, twoPane) =>
                  _handleChannelTap(reg, channel, twoPane),
              onWatch: (channel) => _startViewingFromList(reg, channel),
            ),
    );
  }
}

/// The tab value of the ピン留め tab. A band's tab value is
/// its container id — always a LiveTuner path carrying
/// slashes — so this bare word can never collide with one.
const String livePinnedTabValue = 'pinned';

/// The short tab label of a live band (plan 95): the guide's
/// 地デジ / BS wording for the measured bands, CS alike; an
/// unrecognised band keeps the title the device advertises.
String liveBandTabLabel(LiveBand band) => switch (liveBandKind(band)) {
  LiveBandKind.terrestrial => '地デジ',
  LiveBandKind.bs => 'BS',
  LiveBandKind.cs => 'CS',
  LiveBandKind.other => band.title,
};

/// One live channel's identity display: the channel
/// number and station logo the channel lists provide
/// for it (see _LiveList._resolveChannelDisplay).
/// Either half is null when the lists did not provide it.
typedef LiveChannelDisplay = ({int? channelNumber, List<int>? logoBytes});

class _LiveList extends ConsumerWidget {
  const _LiveList({
    required this.reg,
    required this.selectedId,
    required this.selectedBandId,
    required this.onSelectBand,
    required this.onSelect,
    required this.onWatch,
  });

  final RegisteredNasne reg;
  final String? selectedId;
  final String? selectedBandId;
  final ValueChanged<String> onSelectBand;
  final void Function(LiveChannel channel, bool twoPane) onSelect;

  /// Starts viewing a channel from its row menu's
  /// 視聴する: the list's own start (the double-click's),
  /// at the saved playback quality.
  final ValueChanged<LiveChannel> onWatch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bands = ref.watch(liveChannelsProvider(reg));
    final showSubchannels = ref.watch(showSubchannelsProvider);
    final hiddenChannels = ref.watch(hiddenChannelsProvider);
    final pinnedChannels = ref.watch(pinnedChannelsProvider);
    return asyncSection(bands, (list) {
      // The guide's subchannel switch applies to this list
      // too (plan 95): the same setting, not a new one. The
      // viewer's not-watched channels drop out as well
      // (owner request 2026-11-26), under the same choice
      // the programme guide applies.
      final visibleBands = liveBandsWithHiddenChannels(
        liveBandsWithSubchannelSetting(list, showSubchannels),
        hiddenChannels,
      );
      final channels = [for (final band in visibleBands) ...band.channels];
      if (channels.isEmpty) {
        return const Center(child: Text('視聴可能なチャンネルがありません'));
      }
      // The rows' channel display (number + logo),
      // resolved from the channel lists the recorded
      // rows' way. It is resolved on every variant, not
      // only under the torne style (owner report
      // 2026-12-03).
      final channelDisplay = _resolveChannelDisplay(ref, channels);
      // One tab per band that actually offers a channel; the
      // selected band survives refreshes by container id and
      // falls back to the first tab when it is gone. Ahead of
      // them sits the ピン留め tab, selected under its own
      // value rather than a container id.
      final tabBands = [
        for (final band in visibleBands)
          if (band.channels.isNotEmpty) band,
      ];
      final pinnedSelected = selectedBandId == livePinnedTabValue;
      final selectedBand = pinnedSelected
          ? null
          : tabBands.firstWhere(
              (band) => band.containerId == selectedBandId,
              orElse: () => tabBands.first,
            );
      // The rows on screen: on the ピン留め tab, the pinned
      // channels across every band — read off the already
      // filtered bands, so a not-watched channel stays out
      // even while it is pinned — and on a band tab, the
      // selected band's channels.
      final listedChannels = pinnedSelected
          ? pinnedLiveChannels(visibleBands, pinnedChannels)
          : selectedBand!.channels;
      return LayoutBuilder(
        builder: (context, constraints) {
          // One width decides both the layout and the tap
          // behaviour: the width this list actually gets. Reading
          // the MediaQuery window width for the tap instead left
          // a band (window >= breakpoint, list < breakpoint, e.g.
          // a 1024-wide iPad in landscape past the shell's rail)
          // where a tap updated only the selection and opened
          // nothing. See titles_screen.dart for the full note.
          final twoPane = constraints.maxWidth >= twoPaneBreakpoint;
          final listView = ListView(
            children: [
              for (final channel in listedChannels)
                _LiveChannelRow(
                  reg: reg,
                  channel: channel,
                  channelDisplay: channelDisplay[channel.id],
                  selected: channel.id == selectedId,
                  twoPane: twoPane,
                  pinnedChannels: pinnedChannels,
                  onSelect: onSelect,
                  onWatch: onWatch,
                  onTogglePin: (key, pinned) => ref
                      .read(pinnedChannelsProvider.notifier)
                      .setPinned(key, !pinned),
                ),
            ],
          );
          // The ピン留め tab before anything is pinned: the
          // same centred empty form as the no-channels case,
          // saying how a channel gets pinned.
          final listArea = pinnedSelected && listedChannels.isEmpty
              ? const Center(
                  child: Text(
                    'ピン留めしたチャンネルがありません\n'
                    '各チャンネルのピンのアイコンから登録できます',
                    textAlign: TextAlign.center,
                  ),
                )
              : listView;
          final segments = <ButtonSegment<String>>[
            const ButtonSegment<String>(
              value: livePinnedTabValue,
              label: Text('ピン留め'),
            ),
            for (final band in tabBands)
              ButtonSegment<String>(
                value: band.containerId,
                label: Text(liveBandTabLabel(band)),
              ),
          ];
          final content = Column(
            children: [
              if (segments.length > 1)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: SegmentedButton<String>(
                    segments: segments,
                    selected: {
                      pinnedSelected
                          ? livePinnedTabValue
                          : selectedBand!.containerId,
                    },
                    onSelectionChanged: (selection) =>
                        onSelectBand(selection.first),
                  ),
                ),
              Expanded(child: listArea),
            ],
          );
          if (!twoPane) return content;
          LiveChannel? selected;
          for (final channel in channels) {
            if (channel.id == selectedId) selected = channel;
          }
          return Row(
            children: [
              Expanded(flex: 5, child: content),
              const VerticalDivider(thickness: 1, width: 1),
              Expanded(
                flex: 6,
                child: selected == null
                    ? const Center(child: Text('チャンネルを選択してください'))
                    : LiveChannelDetailView(reg: reg, channel: selected),
              ),
            ],
          );
        },
      );
    }, onRetry: () => ref.invalidate(liveChannelsProvider(reg)));
  }

  /// Resolves the rows' per-channel display (number +
  /// logo) from the channel lists and logo maps, the
  /// recorded titles' way (see titles_screen.dart): a
  /// live channel is matched to its band's channel list
  /// on the service id — the DIDL id's identity space is
  /// the channel list's — and the number shown is that
  /// entry's own channelNumber, so a channel reads as the
  /// same number here as on the recorded and reservation
  /// rows. The BS / CS lists are only watched when a
  /// channel of the band is actually listed, and every
  /// band's logos come from the unit the same way (CS
  /// measured 2026-12-02, see cs_epg_providers.dart).
  /// A channel the loaded lists do not carry gets an
  /// empty display — its row keeps just its texts, in
  /// the same fixed-width column.
  Map<String, LiveChannelDisplay> _resolveChannelDisplay(
    WidgetRef ref,
    List<LiveChannel> channels,
  ) {
    bool hasBand(int type) =>
        channels.any((c) => _liveBroadcastingType(c) == type);
    final terrestrial =
        ref.watch(channelsProvider(reg)).value ?? const <Channel>[];
    final needsBs = hasBand(bsBroadcastingType);
    final bs = needsBs
        ? (ref.watch(bsChannelsProvider(reg)).value ?? const <Channel>[])
        : const <Channel>[];
    final needsCs = hasBand(csBroadcastingType);
    final cs = needsCs
        ? (ref.watch(csChannelsProvider(reg)).value ?? const <Channel>[])
        : const <Channel>[];
    final terrestrialLogos =
        ref.watch(channelLogosProvider(reg)).value ?? const <int, List<int>>{};
    final bsLogos = needsBs
        ? (ref.watch(bsChannelLogosProvider(reg)).value ??
              const <int, List<int>>{})
        : const <int, List<int>>{};
    final csLogos = needsCs
        ? (ref.watch(csChannelLogosProvider(reg)).value ??
              const <int, List<int>>{})
        : const <int, List<int>>{};
    final lists = <int, List<Channel>>{
      terrestrialBroadcastingType: terrestrial,
      bsBroadcastingType: bs,
      csBroadcastingType: cs,
    };
    final logoMaps = <int, Map<int, List<int>>>{
      terrestrialBroadcastingType: terrestrialLogos,
      bsBroadcastingType: bsLogos,
      csBroadcastingType: csLogos,
    };
    final out = <String, LiveChannelDisplay>{};
    for (final channel in channels) {
      final type = _liveBroadcastingType(channel);
      final serviceId = channel.serviceId;
      if (type == null || serviceId == null) continue;
      Channel? match;
      for (final c in lists[type]!) {
        if (c.serviceId == serviceId) {
          match = c;
          break;
        }
      }
      out[channel.id] = (
        channelNumber: match?.channelNumber,
        logoBytes: logoMaps[type]![serviceId],
      );
    }
    return out;
  }
}

/// One channel row of the live list: the channel name and
/// the programme now on air, its pin toggle, and — behind
/// a right click or a long press — the channel's menu
/// (owner request 2026-11-29, see live_menu_policy.dart).
/// The tap keeps its plain meaning (select in the
/// two-pane layout, open the detail in the one-pane one;
/// a second tap in the two-pane layout is the screen's
/// double-click start), and the hold that opened the menu
/// leaves a tap tail on the lift, which is swallowed once
/// so the hold neither selects nor navigates.
class _LiveChannelRow extends ConsumerStatefulWidget {
  const _LiveChannelRow({
    required this.reg,
    required this.channel,
    required this.channelDisplay,
    required this.selected,
    required this.twoPane,
    required this.pinnedChannels,
    required this.onSelect,
    required this.onWatch,
    required this.onTogglePin,
  });

  final RegisteredNasne reg;
  final LiveChannel channel;

  /// The channel's resolved number and logo; null when
  /// the channel carried no broadcast identity to
  /// resolve. The row leads with them on every variant
  /// (see _channelLeading).
  final LiveChannelDisplay? channelDisplay;
  final bool selected;
  final bool twoPane;
  final Set<String> pinnedChannels;
  final void Function(LiveChannel channel, bool twoPane) onSelect;
  final ValueChanged<LiveChannel> onWatch;

  /// Flips the pin of the channel with the given key.
  final void Function(String key, bool pinned) onTogglePin;

  @override
  ConsumerState<_LiveChannelRow> createState() => _LiveChannelRowState();
}

class _LiveChannelRowState extends ConsumerState<_LiveChannelRow> {
  Timer? _longPressTimer;
  int? _longPressPointer;
  Offset? _longPressStart;

  /// The last hold opened the menu: the tap the finger's
  /// lift still delivers is that hold's tail, not a tap
  /// on the row, and is swallowed once — by whichever of
  /// the row's actions it lands on (the tile's tap, the
  /// pin toggle). A fresh press clears a leftover — a
  /// menu dismissed from its barrier never delivers the
  /// tap, and the next press on the row is a new gesture,
  /// not that hold's tail.
  bool _swallowNextTap = false;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    super.dispose();
  }

  /// A right click (a secondary mouse button press) on
  /// the row opens the channel's menu at the press
  /// point. A touch press starts the hold the long press
  /// is timed from, the same pair of arrangements as the
  /// titles list's listener.
  void _onRowPointerDown(PointerDownEvent event) {
    if ((event.buttons & kSecondaryMouseButton) != 0) {
      unawaited(_showChannelMenu(event.position));
      return;
    }
    if ((event.buttons & kPrimaryButton) != 0) {
      _swallowNextTap = false;
      if (event.kind == PointerDeviceKind.touch) {
        _longPressPointer = event.pointer;
        _longPressStart = event.position;
        _longPressTimer?.cancel();
        _longPressTimer = Timer(kLongPressTimeout, _onRowLongPressFired);
      }
    }
  }

  /// The held touch reached the long-press timeout still
  /// down: open the menu where the press began.
  void _onRowLongPressFired() {
    _longPressTimer = null;
    final start = _longPressStart;
    _longPressPointer = null;
    _longPressStart = null;
    if (start != null && mounted) {
      unawaited(_showChannelMenu(start));
    }
  }

  /// Ends a tracked hold without opening the menu: the
  /// finger lifted or the press was cancelled before the
  /// timeout.
  void _onRowPointerEnd(PointerEvent event) {
    if (event.pointer != _longPressPointer) return;
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _longPressPointer = null;
    _longPressStart = null;
  }

  /// A tracked press that wanders past the touch slop is
  /// a scroll of the list, not a hold: it stops being a
  /// long press.
  void _onRowPointerMove(PointerMoveEvent event) {
    if (event.pointer != _longPressPointer) return;
    final start = _longPressStart;
    if (start != null && (event.position - start).distance > kTouchSlop) {
      _onRowPointerEnd(event);
    }
  }

  /// The channel's menu at [position], the guide tile
  /// menu's shape: showMenu over a zero-size rect at the
  /// press point, its items from live_menu_policy. The
  /// menu always opens — 視聴する is always among its
  /// actions — so the hold's tap tail is swallowed
  /// before it opens, as the guide tile's menu swallows
  /// its own.
  Future<void> _showChannelMenu(Offset position) async {
    final channel = widget.channel;
    final actions = liveMenuActions(
      programStart: channel.programStart,
      programEnd: channel.programEnd,
      now: DateTime.now(),
      canRecord: _liveChannelCanRecord(channel),
    );
    _swallowNextTap = true;
    final overlay = Overlay.of(context).context.findRenderObject()!;
    final chosen = await showMenu<LiveMenuAction>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 0, 0),
        Offset.zero & (overlay as RenderBox).size,
      ),
      items: [for (final action in actions) liveMenuItem(action)],
    );
    if (chosen == null || !mounted) return;
    switch (chosen) {
      case LiveMenuAction.watch:
        widget.onWatch(channel);
      case LiveMenuAction.record:
        await _recordChannelProgramme();
    }
  }

  /// The menu's 録画: reserves the programme now on air
  /// on this channel, the live player's record drive and
  /// its wording (see _recordOnAirProgrammeFromMenu).
  Future<void> _recordChannelProgramme() async {
    await _recordOnAirProgrammeFromMenu(
      context: context,
      ref: ref,
      reg: widget.reg,
      channel: widget.channel,
    );
  }

  /// Consumes the hold's tap tail, when one is pending:
  /// the first of the row's actions the lift delivers to
  /// eats it and does nothing.
  bool _consumeSwallow() {
    if (!_swallowNextTap) return false;
    _swallowNextTap = false;
    return true;
  }

  void _handleTap() {
    if (_consumeSwallow()) return;
    widget.onSelect(widget.channel, widget.twoPane);
  }

  /// The row's pin toggle: filled while the channel is
  /// pinned, outlined otherwise, and the choice persists
  /// through the pinned-channels notifier. A channel whose
  /// item carried no broadcast identity cannot be pinned
  /// (the pin filter's rule), so its toggle is shown
  /// disabled rather than pretending it works — the same
  /// treatment as the 見ないチャンネル page's switches.
  Widget _pinToggle() {
    final channel = widget.channel;
    final key = liveChannelKeyOf(channel);
    if (key == null) {
      return const IconButton(
        icon: Icon(Icons.push_pin_outlined),
        tooltip: 'ピン留め',
        onPressed: null,
      );
    }
    final pinned = widget.pinnedChannels.contains(key);
    return IconButton(
      icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
      tooltip: pinned ? 'ピン留めを外す' : 'ピン留め',
      onPressed: () {
        if (_consumeSwallow()) return;
        widget.onTogglePin(key, pinned);
      },
    );
  }

  /// The row's leading (owner request 2026-12-02, the
  /// official live list's shape): the station logo over
  /// the channel number, in a column of one fixed width,
  /// so the rows' texts start at the same edge whether
  /// the band provides a logo (terrestrial / BS / CS)
  /// or only a number, and whether the number resolved
  /// at all. The logo slot keeps its height when no logo
  /// paints, for the same reason. Every variant leads
  /// this way (owner report 2026-12-03); the classic
  /// icon leading is gone.
  Widget _channelLeading(BuildContext context) {
    final display = widget.channelDisplay;
    return SizedBox(
      width: 56,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 24,
            child: display?.logoBytes == null
                ? null
                : Image.memory(
                    Uint8List.fromList(display!.logoBytes!),
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.high,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
          ),
          if (display?.channelNumber != null)
            Text(
              torneChannelNumberText(display!.channelNumber!),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final channel = widget.channel;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onRowPointerDown,
      onPointerMove: _onRowPointerMove,
      onPointerUp: _onRowPointerEnd,
      onPointerCancel: _onRowPointerEnd,
      child: ListTile(
        selected: widget.selected,
        // The rows are tightened (owner request
        // 2026-11-26): the vertical padding is
        // half the plan-95 large-row value and
        // the tile density is compact, so more
        // channels fit on screen at once —
        // measured on a two-line row, 88 down
        // to 68 logical pixels. Font sizes are
        // untouched and the subtitle keeps its
        // two lines, so the channel name and
        // the current programme read as before.
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 4,
        ),
        visualDensity: VisualDensity.compact,
        leading: _channelLeading(context),
        title: Text(channel.channelName ?? channel.programTitle),
        subtitle: Text(
          _channelSubtitle(channel),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: _pinToggle(),
        onTap: _handleTap,
      ),
    );
  }
}

/// One row of the live channel menu (see
/// live_menu_policy.dart for which actions a channel
/// gets, and their order). The words and icons are the
/// programme guide menu's, so the two menus read alike.
PopupMenuItem<LiveMenuAction> liveMenuItem(LiveMenuAction action) {
  final (icon, label) = switch (action) {
    LiveMenuAction.watch => (Icons.live_tv, '視聴する'),
    LiveMenuAction.record => (Icons.fiber_manual_record, '録画'),
  };
  return PopupMenuItem<LiveMenuAction>(
    value: action,
    child: Row(
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 8),
        Text(label),
      ],
    ),
  );
}

/// The programme-guide broadcasting type of a live band
/// kind: the guide side each measured band has (the
/// terrestrial / BS / CS guides), null for a band the
/// guide does not cover.
int? _broadcastingTypeForKind(LiveBandKind kind) => switch (kind) {
  LiveBandKind.terrestrial => terrestrialBroadcastingType,
  LiveBandKind.bs => bsBroadcastingType,
  LiveBandKind.cs => csBroadcastingType,
  LiveBandKind.other => null,
};

/// The broadcasting type of the band [channel] was
/// listed under, read off the band id the channel
/// carries: the detail pane holds the channel but not
/// its band, and the id is the band's own container id.
int? _liveBroadcastingType(LiveChannel channel) =>
    _broadcastingTypeForKind(liveBandKindForContainerId(channel.bandId));

/// Whether [channel]'s on-air programme can be recorded
/// from the live side at all: its band has a programme
/// guide side and the channel carries the full broadcast
/// identity the guide is matched on — the same two
/// conditions the player's zap-target actions ask (see
/// _liveProgrammeActionsFor). A channel failing either
/// has nothing the record action could resolve, so its
/// menu offers no 録画.
bool _liveChannelCanRecord(LiveChannel channel) =>
    _liveBroadcastingType(channel) != null &&
    channel.networkId != null &&
    channel.transportStreamId != null &&
    channel.serviceId != null;

/// The live channel menu's 録画 run (owner request
/// 2026-11-29): the programme now on air on [channel],
/// reserved through the live player's own record drive —
/// the on-air event resolved in the guide, then the
/// shared guide-event create (see _recordOnAirProgramme)
/// — and reported in that drive's wording, the way the
/// player's record button reports (liveRecordResultMessage
/// in a snackbar).
Future<void> _recordOnAirProgrammeFromMenu({
  required BuildContext context,
  required WidgetRef ref,
  required RegisteredNasne reg,
  required LiveChannel channel,
}) async {
  final broadcastingType = _liveBroadcastingType(channel);
  if (broadcastingType == null) return;
  final result = await _recordOnAirProgramme(
    ref: ref,
    reg: reg,
    channel: channel,
    broadcastingType: broadcastingType,
  );
  if (context.mounted) showSnack(context, liveRecordResultMessage(result));
}

/// The list subtitle: the on-air time range and programme title
/// (the channel name already heads the tile), or the programme
/// outline when the item carried no channel name.
String _channelSubtitle(LiveChannel channel) {
  final start = channel.programStart;
  final end = channel.programEnd;
  final range = start != null && end != null
      ? '${formatTimeJst(start)}–${formatTimeJst(end)} '
      : '';
  if (channel.channelName != null) return '$range${channel.programTitle}';
  return '$range${channel.description ?? ''}';
}

/// The live channel carrying a programme-guide service,
/// matched on the (networkId, transportStreamId, serviceId)
/// triple the DIDL ids and the guide share (plan 95); null
/// when the LiveTuner tree has no such channel.
LiveChannel? liveChannelForService(
  List<LiveBand> bands, {
  required int networkId,
  required int transportStreamId,
  required int serviceId,
}) {
  for (final band in bands) {
    for (final channel in band.channels) {
      if (channel.networkId == networkId &&
          channel.transportStreamId == transportStreamId &&
          channel.serviceId == serviceId) {
        return channel;
      }
    }
  }
  return null;
}

/// From the programme guide to live viewing (plan 95):
/// resolves the guide channel's live channel and opens its
/// detail page, where the 視聴 button starts playback. When
/// the channel cannot be resolved — a band the LiveTuner
/// tree does not carry, or a failed fetch — a snackbar says
/// so instead of navigating nowhere.
Future<void> openLiveChannelForEpg(
  BuildContext context,
  WidgetRef ref, {
  required RegisteredNasne reg,
  required Channel channel,
}) async {
  final List<LiveBand> bands;
  try {
    bands = await ref.read(liveChannelsProvider(reg).future);
  } catch (_) {
    if (context.mounted) showSnack(context, 'チャンネル情報を取得できませんでした');
    return;
  }
  final live = liveChannelForService(
    bands,
    networkId: channel.networkId,
    transportStreamId: channel.transportStreamId,
    serviceId: channel.serviceId,
  );
  if (!context.mounted) return;
  if (live == null) {
    showSnack(context, '視聴可能なチャンネルが見つかりません');
    return;
  }
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => LiveChannelDetailPage(reg: reg, channelId: live.id),
    ),
  );
}

/// Starts viewing [channel]: the flow the detail pane's
/// 視聴 button and the channel list's double-click share.
/// The engine's live start runs at the res [useMobile]
/// picks — the detail visit's quality choice in the
/// detail, the saved quality from the list; the detail
/// also starts from the saved quality, so both starts
/// pick alike — with the zap targets of the channel's
/// band, under the shared launcher's failure handling.
/// [onStarting] runs at the moment the start itself
/// begins, after the pre-checks have passed: the detail
/// view marks its button busy there (plan 35).
Future<void> startLiveChannelViewing({
  required BuildContext context,
  required WidgetRef ref,
  required RegisteredNasne reg,
  required LiveChannel channel,
  required bool useMobile,
  VoidCallback? onStarting,
}) async {
  final engine = ref.read(deviceServicesProvider(reg)).playback;
  if (!engine.isSupported) {
    await showPlaybackUnsupportedDialog(context, subject: 'TV視聴');
    return;
  }
  if (channel.res.isEmpty) {
    showSnack(context, '視聴可能なコンテンツがありません');
    return;
  }
  final res =
      (useMobile ? channel.mobileRes : channel.originalRes) ??
      channel.res.first;
  onStarting?.call();
  await startPlaybackAndShowPlayer(
    context: context,
    ref: ref,
    start: () => engine.startLivePlayback(channel, res),
    buildPlayer: (session) {
      final zap = _liveZapTargetsFor(
        ref: ref,
        reg: reg,
        channel: channel,
        useMobile: useMobile,
        engine: engine,
      );
      return PlayerScreen(
        title: channel.channelName ?? channel.programTitle,
        session: session,
        live: true,
        zapTargets: zap?.targets,
        zapIndex: zap?.index ?? 0,
        zapReg: reg,
        liveProgramme: _liveProgrammeQueryFor(
          ref: ref,
          reg: reg,
          channel: channel,
        ),
      );
    },
    unsupportedSubject: 'TV視聴',
    startFailureMessage: '視聴を開始できませんでした',
  );
}

/// The zap targets for viewing [channel] (channel
/// movement inside the player, owner request
/// 2026-11-23): the playable channels of the same band,
/// in the order the live list shows them — the
/// subchannel setting applied, as the list applies it —
/// each with the start the viewing runs, at [useMobile]'s
/// quality, its broadcast identity for the player's
/// channel panel (logo and number, owner request
/// 2026-12-02) and the portrait panel's cast button
/// (the full broadcast triple, 2026-12-03), and the index
/// of [channel] among them. Null
/// when the channel list is not at hand (its fetch has
/// not landed) or the band offers no second playable
/// channel: the player then keeps its plain title and
/// offers no movement.
({List<PlayerZapTarget> targets, int index})? _liveZapTargetsFor({
  required WidgetRef ref,
  required RegisteredNasne reg,
  required LiveChannel channel,
  required bool useMobile,
  required PlaybackEngine engine,
}) {
  final bands = ref.read(liveChannelsProvider(reg)).value;
  if (bands == null) return null;
  // The same two filters the list applies, so zapping
  // inside the player walks the channels the viewer
  // actually sees — a not-watched channel is never zapped
  // into either.
  final visible = liveBandsWithHiddenChannels(
    liveBandsWithSubchannelSetting(bands, ref.read(showSubchannelsProvider)),
    ref.read(hiddenChannelsProvider),
  );
  for (final band in visible) {
    if (!band.channels.any((c) => c.id == channel.id)) continue;
    final targets = <PlayerZapTarget>[];
    var index = -1;
    for (final c in band.channels) {
      if (c.res.isEmpty) continue;
      if (c.id == channel.id) index = targets.length;
      final res = (useMobile ? c.mobileRes : c.originalRes) ?? c.res.first;
      final actions = _liveProgrammeActionsFor(
        ref: ref,
        reg: reg,
        band: band,
        channel: c,
      );
      targets.add(
        PlayerZapTarget(
          name: c.channelName ?? c.programTitle,
          start: () => engine.startLivePlayback(c, res),
          broadcastingType: _liveBroadcastingType(c),
          serviceId: c.serviceId,
          networkId: c.networkId,
          transportStreamId: c.transportStreamId,
          record: actions?.record,
          programmeState: actions?.programmeState,
          stopProgramme: actions?.stopProgramme,
          programme: _liveProgrammeQueryFor(ref: ref, reg: reg, channel: c),
        ),
      );
    }
    if (targets.length < 2 || index < 0) return null;
    return (targets: targets, index: index);
  }
  return null;
}

/// The programme actions a zap target for [channel] in
/// [band] carries (user-fork addition, 2026-11-26):
/// record, state and stop for the programme now on air
/// on the channel, as one set (see PlayerZapTarget).
/// Only the terrestrial and BS bands carry them — the
/// programme guide, which the actions resolve the
/// on-air programme in, has no CS side, the same limit
/// the reservation form has — and only a channel with
/// its full broadcast identity can be found in the
/// guide at all.
({
  Future<LiveRecordResult> Function() record,
  Future<LiveProgrammeReservationState> Function() programmeState,
  Future<LiveRecordStopResult> Function() stopProgramme,
})?
_liveProgrammeActionsFor({
  required WidgetRef ref,
  required RegisteredNasne reg,
  required LiveBand band,
  required LiveChannel channel,
}) {
  final broadcastingType = _broadcastingTypeForKind(liveBandKind(band));
  if (broadcastingType == null ||
      channel.networkId == null ||
      channel.transportStreamId == null ||
      channel.serviceId == null) {
    return null;
  }
  return (
    record: () => _recordOnAirProgramme(
      ref: ref,
      reg: reg,
      channel: channel,
      broadcastingType: broadcastingType,
    ),
    programmeState: () => _onAirProgrammeState(
      ref: ref,
      reg: reg,
      channel: channel,
      broadcastingType: broadcastingType,
    ),
    stopProgramme: () => _stopOnAirProgramme(
      ref: ref,
      reg: reg,
      channel: channel,
      broadcastingType: broadcastingType,
    ),
  );
}

/// The programme now on air on [channel], resolved in
/// the programme guide at the moment of the call: the
/// guide service carrying the channel's broadcast
/// identity, and the event in it that covers now (see
/// player_record_policy). Null when the guide cannot
/// be fetched, has no such service, or no event in it
/// is on air. The guide is read through its provider
/// each time, so an action run after a zap — or long
/// into a viewing — resolves the programme then on
/// air, not the one at open.
Future<({Channel channel, EpgEvent event})?> _onAirProgramme({
  required WidgetRef ref,
  required RegisteredNasne reg,
  required LiveChannel channel,
  required int broadcastingType,
}) async {
  final EpgGuide guide;
  try {
    guide = await ref.read(
      (switch (broadcastingType) {
        bsBroadcastingType => bsEpgGuideProvider(reg),
        csBroadcastingType => csEpgGuideProvider(reg),
        _ => epgGuideProvider(reg),
      }).future,
    );
  } catch (e) {
    ref.read(diagLogProvider)(
      DiagCategory.ui,
      'live: programme guide fetch for the record action failed: $e',
    );
    return null;
  }
  final service = guideServiceForLiveChannel(
    guide,
    networkId: channel.networkId,
    transportStreamId: channel.transportStreamId,
    serviceId: channel.serviceId,
  );
  if (service == null) return null;
  final event = onAirEvent(service.events, DateTime.now());
  if (event == null) return null;
  return (channel: service.channel, event: event);
}

/// The programme now on air on [channel], with the one
/// that follows it, for the player's portrait layout
/// (user-fork addition, 2026-12-03): the on-air event
/// resolved in the guide the record action's way (see
/// [_onAirProgramme]), plus its successor in the same
/// service (see player_portrait_policy). Null when the
/// guide cannot be fetched, has no such service, or no
/// event in it is on air — the panel then shows the
/// channel alone.
Future<PlayerLiveProgramme?> _liveProgrammeInfo({
  required WidgetRef ref,
  required RegisteredNasne reg,
  required LiveChannel channel,
  required int broadcastingType,
}) async {
  final EpgGuide guide;
  try {
    guide = await ref.read(
      (switch (broadcastingType) {
        bsBroadcastingType => bsEpgGuideProvider(reg),
        csBroadcastingType => csEpgGuideProvider(reg),
        _ => epgGuideProvider(reg),
      }).future,
    );
  } catch (e) {
    ref.read(diagLogProvider)(
      DiagCategory.ui,
      'live: programme guide fetch for the portrait panel failed: $e',
    );
    return null;
  }
  final service = guideServiceForLiveChannel(
    guide,
    networkId: channel.networkId,
    transportStreamId: channel.transportStreamId,
    serviceId: channel.serviceId,
  );
  if (service == null) return null;
  final event = onAirEvent(service.events, DateTime.now());
  if (event == null) return null;
  return PlayerLiveProgramme.fromEvents(
    channel: service.channel,
    current: event,
    next: nextLiveEvent(service.events, event),
  );
}

/// The portrait panel's programme query for [channel]
/// (user-fork addition, 2026-12-03): a closure over
/// [_liveProgrammeInfo] for the channel, or null where
/// the channel cannot be resolved in the guide — it
/// carries no full broadcast identity, or its band has
/// no guide side. Display only: unlike the programme
/// actions (see [_liveProgrammeActionsFor]), every
/// guided band serves, CS included — the guide the
/// panel reads from has a CS side, and nothing is
/// reserved through this path.
Future<PlayerLiveProgramme?> Function()? _liveProgrammeQueryFor({
  required WidgetRef ref,
  required RegisteredNasne reg,
  required LiveChannel channel,
}) {
  final broadcastingType = _liveBroadcastingType(channel);
  if (broadcastingType == null ||
      channel.networkId == null ||
      channel.transportStreamId == null ||
      channel.serviceId == null) {
    return null;
  }
  return () => _liveProgrammeInfo(
    ref: ref,
    reg: reg,
    channel: channel,
    broadcastingType: broadcastingType,
  );
}

/// Creates the reservation for a programme-guide
/// [event] on its guide [channel]: the guide's own
/// creation path, driven as the auto-record checker
/// drives it — the candidate built from the event as a
/// guide reservation is (see [liveRecordCandidate]), an
/// existing reservation for the event reported instead
/// of duplicated, the device conflict check before the
/// create, and the reservation list invalidated after
/// it, so the 予約 screen shows the new reservation
/// without a manual refresh. An event that has already
/// started is reserved with its true start, as the
/// guide's form sends it (see player_record_policy).
///
/// The one create path behind every one-press record
/// action the fork adds: the live player's record
/// action resolves the on-air event and drives this
/// (see [_recordOnAirProgramme]), and the programme
/// search results' row menu drives it with the hit's
/// event (see epg_search_screen.dart).
Future<LiveRecordResult> recordGuideEvent({
  required WidgetRef ref,
  required RegisteredNasne reg,
  required Channel channel,
  required EpgEvent event,
}) async {
  final services = ref.read(deviceServicesProvider(reg));
  final candidate = liveRecordCandidate(channel: channel, event: event);
  try {
    final existing = await ref.read(schedulesProvider(reg).future);
    if (reservationForEvent(existing, channel: channel, event: event) !=
        null) {
      return LiveRecordResult.alreadyReserved;
    }
    final conflicts = await services.schedules.checkConflicts(candidate);
    if (conflicts.isNotEmpty) return LiveRecordResult.conflict;
    await services.schedules.createSchedule(candidate);
  } catch (e) {
    ref.read(diagLogProvider)(
      DiagCategory.ui,
      'record: creating the guide event reservation failed: $e',
    );
    return LiveRecordResult.failed;
  }
  ref.invalidate(schedulesProvider(reg));
  return LiveRecordResult.created;
}

/// Creates the reservation for the programme now on
/// air on [channel] (user-fork addition, 2026-11-26):
/// the on-air event resolved in the guide, then the
/// shared guide-event create (see [recordGuideEvent]).
Future<LiveRecordResult> _recordOnAirProgramme({
  required WidgetRef ref,
  required RegisteredNasne reg,
  required LiveChannel channel,
  required int broadcastingType,
}) async {
  final resolved = await _onAirProgramme(
    ref: ref,
    reg: reg,
    channel: channel,
    broadcastingType: broadcastingType,
  );
  if (resolved == null) return LiveRecordResult.unavailable;
  return recordGuideEvent(
    ref: ref,
    reg: reg,
    channel: resolved.channel,
    event: resolved.event,
  );
}

/// The reservation state of the programme now on air
/// on [channel] (user-fork addition, 2026-11-26): the
/// reservation the on-air event owns, read from the
/// reservation list and classified against now (see
/// player_record_policy). Anything unreadable answers
/// none: the controls then offer recording, and a
/// press re-checks before it creates.
Future<LiveProgrammeReservationState> _onAirProgrammeState({
  required WidgetRef ref,
  required RegisteredNasne reg,
  required LiveChannel channel,
  required int broadcastingType,
}) async {
  final resolved = await _onAirProgramme(
    ref: ref,
    reg: reg,
    channel: channel,
    broadcastingType: broadcastingType,
  );
  if (resolved == null) return LiveProgrammeReservationState.none;
  final List<RecordSchedule> existing;
  try {
    existing = await ref.read(schedulesProvider(reg).future);
  } catch (_) {
    return LiveProgrammeReservationState.none;
  }
  return liveProgrammeReservationState(
    reservation: reservationForEvent(
      existing,
      channel: resolved.channel,
      event: resolved.event,
    ),
    now: DateTime.now(),
  );
}

/// Stops the programme now on air on [channel]
/// (user-fork addition, 2026-11-26): deletes its
/// reservation through the reservation list's own
/// delete — the same call the 予約 screen's delete
/// makes — and invalidates the list, as that delete
/// does. Whether the outcome is worded as stopping a
/// recording or cancelling a reservation follows the
/// state the found reservation is in at the delete.
Future<LiveRecordStopResult> _stopOnAirProgramme({
  required WidgetRef ref,
  required RegisteredNasne reg,
  required LiveChannel channel,
  required int broadcastingType,
}) async {
  final resolved = await _onAirProgramme(
    ref: ref,
    reg: reg,
    channel: channel,
    broadcastingType: broadcastingType,
  );
  if (resolved == null) return LiveRecordStopResult.gone;
  final List<RecordSchedule> existing;
  try {
    existing = await ref.read(schedulesProvider(reg).future);
  } catch (e) {
    ref.read(diagLogProvider)(
      DiagCategory.ui,
      'live: reading the reservations for the stop action failed: $e',
    );
    return LiveRecordStopResult.failed;
  }
  final reservation = reservationForEvent(
    existing,
    channel: resolved.channel,
    event: resolved.event,
  );
  if (reservation == null) return LiveRecordStopResult.gone;
  final recording =
      liveProgrammeReservationState(
        reservation: reservation,
        now: DateTime.now(),
      ) ==
      LiveProgrammeReservationState.recording;
  try {
    await ref
        .read(deviceServicesProvider(reg))
        .schedules
        .deleteSchedule(reservation.id);
  } catch (e) {
    ref.read(diagLogProvider)(
      DiagCategory.ui,
      'live: stopping the on-air programme failed: $e',
    );
    return recording
        ? LiveRecordStopResult.stopFailed
        : LiveRecordStopResult.cancelFailed;
  }
  ref.invalidate(schedulesProvider(reg));
  return recording
      ? LiveRecordStopResult.stopped
      : LiveRecordStopResult.cancelled;
}

/// Detail page for narrow layouts.
class LiveChannelDetailPage extends ConsumerWidget {
  const LiveChannelDetailPage({
    super.key,
    required this.reg,
    required this.channelId,
  });

  final RegisteredNasne reg;
  final String channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bands = ref.watch(liveChannelsProvider(reg));
    return Scaffold(
      appBar: AppBar(title: const Text('チャンネルの詳細')),
      body: asyncSection(bands, (list) {
        for (final band in list) {
          for (final channel in band.channels) {
            if (channel.id == channelId) {
              return LiveChannelDetailView(reg: reg, channel: channel);
            }
          }
        }
        return const Center(child: Text('チャンネルが見つかりません'));
      }, onRetry: () => ref.invalidate(liveChannelsProvider(reg))),
    );
  }
}

/// The channel detail: the current programme's information and
/// the viewing action, with the plan-33 quality choice when the
/// channel offers a mobile resource. The choice starts from the
/// saved playback quality — the original quality until one is
/// saved — and writes changes back to it.
///
/// The viewing block — quality choice, 視聴 button, and the
/// credential note under it — sits directly under the channel
/// information (owner request 2026-11-29): it used to close
/// the page below the description sections, so on the phone
/// the detail had to be scrolled before anything could be
/// watched. The block is the shared layout's, not one
/// variant's alone — this view serves the phone's detail
/// page and the two-pane layouts alike, the title detail's
/// reasoning (see TitleDetailView). A right click or a long
/// press anywhere on the pane opens the channel's menu
/// (see live_menu_policy.dart).
class LiveChannelDetailView extends ConsumerStatefulWidget {
  const LiveChannelDetailView({
    super.key,
    required this.reg,
    required this.channel,
  });

  final RegisteredNasne reg;
  final LiveChannel channel;

  @override
  ConsumerState<LiveChannelDetailView> createState() =>
      _LiveChannelDetailViewState();
}

class _LiveChannelDetailViewState extends ConsumerState<LiveChannelDetailView> {
  /// Playback quality choice (plan 33, shared with recordings).
  /// The visit starts from the saved quality
  /// (playbackQualityProvider) and a change here writes back
  /// to it, so the choice carries to the next viewing. Null
  /// until the viewer touches the choice on this visit — the
  /// saved value, including its asynchronous restore, shows
  /// through meanwhile.
  bool? _useMobileChoice;

  /// The quality in effect on this visit: this screen's own
  /// choice once made, the saved quality otherwise.
  bool get _useMobile => _useMobileChoice ?? ref.read(playbackQualityProvider);

  /// A viewing start is in flight (plan 35 guard, shared with
  /// recordings): while set, the button is disabled and _watch
  /// is re-entrancy-guarded.
  bool _starting = false;

  Timer? _longPressTimer;
  int? _longPressPointer;
  Offset? _longPressStart;

  /// The last hold opened the channel menu: the tap the
  /// finger's lift still delivers is that hold's tail, and
  /// whichever control it lands on — the 視聴 button, the
  /// quality choice — swallows it once instead of acting
  /// on it. A fresh press clears a leftover, the same
  /// arrangement as the channel rows'.
  bool _swallowNextTap = false;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    super.dispose();
  }

  /// A right click (a secondary mouse button press) on
  /// the pane opens the channel's menu at the press
  /// point. A touch press starts the hold the long press
  /// is timed from, the same pair of arrangements as the
  /// channel rows' listener.
  void _onDetailPointerDown(PointerDownEvent event) {
    if ((event.buttons & kSecondaryMouseButton) != 0) {
      unawaited(_showDetailMenu(event.position));
      return;
    }
    if ((event.buttons & kPrimaryButton) != 0) {
      _swallowNextTap = false;
      if (event.kind == PointerDeviceKind.touch) {
        _longPressPointer = event.pointer;
        _longPressStart = event.position;
        _longPressTimer?.cancel();
        _longPressTimer = Timer(kLongPressTimeout, _onDetailLongPressFired);
      }
    }
  }

  /// The held touch reached the long-press timeout still
  /// down: open the menu where the press began.
  void _onDetailLongPressFired() {
    _longPressTimer = null;
    final start = _longPressStart;
    _longPressPointer = null;
    _longPressStart = null;
    if (start != null && mounted) {
      unawaited(_showDetailMenu(start));
    }
  }

  /// Ends a tracked hold without opening the menu: the
  /// finger lifted or the press was cancelled before the
  /// timeout.
  void _onDetailPointerEnd(PointerEvent event) {
    if (event.pointer != _longPressPointer) return;
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _longPressPointer = null;
    _longPressStart = null;
  }

  /// A tracked press that wanders past the touch slop is
  /// a scroll of the detail, not a hold: it stops being a
  /// long press.
  void _onDetailPointerMove(PointerMoveEvent event) {
    if (event.pointer != _longPressPointer) return;
    final start = _longPressStart;
    if (start != null && (event.position - start).distance > kTouchSlop) {
      _onDetailPointerEnd(event);
    }
  }

  /// The channel's menu at [position], the guide tile
  /// menu's shape: showMenu over a zero-size rect at the
  /// press point, its items from live_menu_policy.
  /// 視聴する runs this pane's own start — the 視聴
  /// button's, with this visit's quality choice and the
  /// busy guard — and 録画 runs the shared record drive.
  Future<void> _showDetailMenu(Offset position) async {
    final actions = liveMenuActions(
      programStart: channel.programStart,
      programEnd: channel.programEnd,
      now: DateTime.now(),
      canRecord: _liveChannelCanRecord(channel),
    );
    _swallowNextTap = true;
    final overlay = Overlay.of(context).context.findRenderObject()!;
    final chosen = await showMenu<LiveMenuAction>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 0, 0),
        Offset.zero & (overlay as RenderBox).size,
      ),
      items: [for (final action in actions) liveMenuItem(action)],
    );
    if (chosen == null || !mounted) return;
    // The chosen action is its own press, not the hold's
    // tail: the tail was delivered (and swallowed) while
    // the menu stood open, so a leftover flag must not
    // eat the action itself.
    _swallowNextTap = false;
    switch (chosen) {
      case LiveMenuAction.watch:
        await _watch(context, ref);
      case LiveMenuAction.record:
        await _recordOnAirProgrammeFromMenu(
          context: context,
          ref: ref,
          reg: reg,
          channel: channel,
        );
    }
  }

  /// Consumes the hold's tap tail, when one is pending:
  /// the first control the lift delivers to eats it and
  /// does nothing.
  bool _consumeSwallow() {
    if (!_swallowNextTap) return false;
    _swallowNextTap = false;
    return true;
  }

  RegisteredNasne get reg => widget.reg;
  LiveChannel get channel => widget.channel;

  @override
  Widget build(BuildContext context) {
    final ch = channel;
    // The quality choice in effect: this visit's own choice
    // once made, the saved quality otherwise. Watching the
    // saved quality rebuilds this view when its asynchronous
    // restore lands.
    final bool useMobile =
        _useMobileChoice ?? ref.watch(playbackQualityProvider);
    final originalRes = ch.originalRes;
    final mobileRes = ch.mobileRes;
    final originalLabel = originalRes?.quality == null
        ? '元画質'
        : '元画質 (${resQualityLabel(originalRes!.quality)})';
    final start = ch.programStart;
    final end = ch.programEnd;
    final description = ch.description;
    final longDescription = ch.longDescription;
    final hasLongDescription =
        longDescription != null && longDescription.isNotEmpty;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDetailPointerDown,
      onPointerMove: _onDetailPointerMove,
      onPointerUp: _onDetailPointerEnd,
      onPointerCancel: _onDetailPointerEnd,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // TV: the heading is display-only; it holds focus
          // (TvFocusAnchor) so D-pad traversal can scroll to
          // the top of the detail, and the last description
          // text below holds the end anchor the same way
          // (plan 123; the credential note held it before it
          // moved up with the viewing block).
          TvFocusAnchor(
            child: Text(
              ch.programTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 12),
          if (ch.channelName != null)
            FieldRow(label: 'チャンネル', value: ch.channelName!),
          if (start != null && end != null)
            FieldRow(
              label: '放送時間',
              value:
                  '${formatDateTimeWithWeekdayJst(start)}–${formatTimeJst(end)}',
            ),
          if (ch.genre != null) FieldRow(label: 'ジャンル', value: ch.genre!),
          // The viewing block directly under the channel
          // information (owner request 2026-11-29): quality
          // choice, the 視聴 button, and the credential note
          // riding under the button, as it did at the page's
          // foot. The description sections follow below.
          const SizedBox(height: 24),
          if (mobileRes != null) ...[
            Text('再生画質', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text(originalLabel)),
                const ButtonSegment(value: true, label: Text('モバイル')),
              ],
              selected: {useMobile},
              onSelectionChanged: (selection) {
                if (_consumeSwallow()) return;
                setState(() => _useMobileChoice = selection.first);
                ref
                    .read(playbackQualityProvider.notifier)
                    .set(selection.first);
              },
            ),
            const SizedBox(height: 16),
          ],
          FilledButton.icon(
            onPressed: _starting
                ? null
                : () {
                    if (_consumeSwallow()) return;
                    _watch(context, ref);
                  },
            icon: const Icon(Icons.play_arrow),
            label: const Text('視聴'),
          ),
          const SizedBox(height: 8),
          const Text('視聴には DTCP-IP の資格情報が必要です (設定画面からインポートできます)。'),
          // Remote playback (owner request 2026-12-01):
          // start this channel on the paired TV instead
          // of here. Shown only where the sender runs, a
          // TV is registered, and the channel carries its
          // full broadcast triple — the identity the
          // command names it by.
          if (ref.watch(remoteCastSenderEnabledProvider) &&
              ref.watch(remoteCastTargetProvider) != null &&
              ch.networkId != null &&
              ch.transportStreamId != null &&
              ch.serviceId != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _starting
                  ? null
                  : () {
                      if (_consumeSwallow()) return;
                      _watchOnTv(context, ref);
                    },
              icon: const Icon(Icons.tv_outlined),
              label: const Text('TVで再生'),
            ),
          ],
          if (description != null && description.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('概要', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            if (hasLongDescription)
              Text(description)
            else
              TvFocusAnchor(child: Text(description)),
          ],
          if (longDescription != null && longDescription.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('詳細', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            TvFocusAnchor(child: Text(longDescription)),
          ],
        ],
      ),
    );
  }

  /// Sends this channel to the paired TV (remote
  /// playback): the TV resolves the broadcast triple
  /// against the unit and starts viewing there.
  Future<void> _watchOnTv(BuildContext context, WidgetRef ref) async {
    await sendRemoteCastCommand(
      context,
      ref,
      RemoteCastCommand.playLive(
        unitHost: reg.host,
        networkId: channel.networkId!,
        transportStreamId: channel.transportStreamId!,
        serviceId: channel.serviceId!,
      ),
    );
  }

  Future<void> _watch(BuildContext context, WidgetRef ref) async {
    if (_starting) return;
    try {
      await startLiveChannelViewing(
        context: context,
        ref: ref,
        reg: reg,
        channel: channel,
        useMobile: _useMobile,
        onStarting: () {
          if (mounted) setState(() => _starting = true);
        },
      );
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }
}
