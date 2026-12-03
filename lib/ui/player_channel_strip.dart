/// The all-channel programme strip overlaid on the
/// live player's picture (owner request 2026-12-03;
/// see player_channel_strip_policy.dart for the
/// feature's scope and terms): a header naming the
/// strip and its band with the 今 / 次 switch, and a
/// row of channel cards — logo, number, name, the
/// programme and its span, a progress track under the
/// programme on air — the watched channel highlighted,
/// a tap on a card zapping the viewing to it.
///
/// The strip is a separate widget for the same reason
/// the standing channel panel is (see
/// [PlayerChannelPanel]): the real player screen
/// cannot be pumped in a widget test (media_kit's
/// Player needs libmpv), so the strip takes plain
/// values and callbacks and is pumped on its own. The
/// screen hands it the zap targets in strip form —
/// name, broadcast identity and the programme query
/// each target already carries — and the zap itself;
/// the strip adds no playback feature of its own.
///
/// Visibility rides the stock controls' show-and-fade
/// the way the chapter ticks overlay does (see
/// _ChapterTicksOverlay in player_screen.dart): a
/// translucent listener over the whole picture notes
/// every pointer, raises the strip and restarts the
/// hide timer, whose length is the controls theme's
/// own hover duration, read at build. The strip stands
/// at the picture's bottom, clear of the controls'
/// bottom bars by the clearance the policy computes
/// from the same theme. Like the screen's other
/// overlays it lives beside the video, so the video's
/// own fullscreen — which carries the video alone —
/// does not show it.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../app/bs_epg_providers.dart';
import '../app/cs_epg_providers.dart';
import '../app/state.dart';
import '../core/core.dart';
import 'player_channel_strip_policy.dart';
import 'player_chapter_policy.dart';
import 'player_portrait_policy.dart';
import 'torne_style_policy.dart';

/// One channel of the strip, in the form the player
/// screen hands over from a zap target: the name the
/// card shows, the broadcast identity the logo and
/// number resolution matches on, and the query that
/// resolves the programme on the channel — the
/// portrait layout's own query, asked here of every
/// channel (see player_portrait_policy). A channel
/// carrying no query shows its identity alone.
class PlayerStripChannel {
  const PlayerStripChannel({
    required this.name,
    this.broadcastingType,
    this.serviceId,
    this.programmeQuery,
  });

  /// Display name: the channel's name, as the player
  /// names it.
  final String name;

  /// The channel's broadcast identity: the
  /// programme-guide broadcasting type of its band and
  /// its service id in it. Null where the channel
  /// carried none: the card then resolves to neither a
  /// logo nor a number and keeps its name alone, in the
  /// same fixed shape as its resolved neighbours.
  final int? broadcastingType;
  final int? serviceId;

  /// Resolves the programme now on air on this
  /// channel, with the one that follows it. Null where
  /// the channel cannot be resolved in the guide.
  final Future<PlayerLiveProgramme?> Function()? programmeQuery;
}

/// One strip channel's resolved card display: the
/// channel number and logo bytes its identity row
/// shows, either of which may be missing (see
/// [PlayerChannelStripOverlay]).
typedef PlayerStripDisplay = ({int? channelNumber, List<int>? logoBytes});

/// The watched channel's card colour: the reference
/// strip's blue, deep enough for its white text.
const Color channelStripCurrentCardColor = Color(0xFF1E88E5);

/// The progress colour of a card's programme on air:
/// the reference strip's green.
const Color channelStripProgressColor = Color(0xFF66BB6A);

/// The all-channel programme strip, overlaid on the
/// whole viewing area (see the library comment). The
/// overlay is transparent to the picture except for
/// the strip itself: its listener only notes pointers,
/// and the cards' taps are the only gestures it takes.
class PlayerChannelStripOverlay extends ConsumerStatefulWidget {
  const PlayerChannelStripOverlay({
    super.key,
    required this.reg,
    required this.channels,
    required this.currentIndex,
    required this.enabled,
    required this.onSelect,
  });

  /// The unit the channels belong to; null keeps the
  /// cards without logos and numbers (the names alone,
  /// in the same fixed shape).
  final RegisteredNasne? reg;

  /// The band's channels, in the order the live list
  /// shows them — the player's zap targets in strip
  /// form.
  final List<PlayerStripChannel> channels;

  /// The channel being watched: its card is
  /// highlighted, and a showing brings it to the
  /// strip's leading edge.
  final int currentIndex;

  /// Whether a tap moves the viewing (false while a
  /// zap is in flight, the state the screen holds).
  final bool enabled;

  /// Moves the viewing to the tapped channel: the
  /// player's own zap.
  final ValueChanged<int> onSelect;

  @override
  ConsumerState<PlayerChannelStripOverlay> createState() =>
      _PlayerChannelStripOverlayState();
}

class _PlayerChannelStripOverlayState
    extends ConsumerState<PlayerChannelStripOverlay> {
  bool _visible = false;
  Timer? _hideTimer;

  /// The hover duration of the controls theme resolved
  /// by the latest build; the hide timer mirrors it, as
  /// the chapter ticks' does.
  Duration _hoverDuration = const Duration(seconds: 3);

  /// Which programme the cards show （今 / 次）.
  ChannelStripProgrammeMode _mode = ChannelStripProgrammeMode.current;

  /// The channels' programmes, as last resolved: one
  /// entry per channel of [_resolvedChannels], null
  /// where a channel resolved to none.
  List<PlayerLiveProgramme?>? _programmes;

  /// The channels [_programmes] belongs to, compared
  /// by value (the screen rebuilds the strip's list on
  /// every build from the same targets).
  List<PlayerStripChannel> _resolvedChannels = const [];

  bool _resolving = false;
  DateTime? _lastResolveAt;
  int _resolveTicket = 0;

  /// The clock the cards' progress reads, taken when
  /// the strip is raised and when a resolution lands:
  /// a glance, not a countdown.
  DateTime _now = DateTime.now();

  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _hideTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PlayerChannelStripOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameChannels(oldWidget.channels, widget.channels)) {
      // A new band's channels (a viewing opened from
      // another band's list): the old programmes belong
      // to the old channels and go; a showing strip
      // asks for the new ones.
      _programmes = null;
      _resolvedChannels = const [];
      if (_visible) _ensureProgrammes();
    }
    if (oldWidget.currentIndex != widget.currentIndex && _visible) {
      _scrollToCurrent();
    }
  }

  /// Whether two strip channel lists are the same
  /// channels: same length, and each entry's name and
  /// broadcast identity equal. The programme queries
  /// are the targets' own closures and ride along with
  /// the identities.
  bool _sameChannels(
    List<PlayerStripChannel> a,
    List<PlayerStripChannel> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].name != b[i].name ||
          a[i].broadcastingType != b[i].broadcastingType ||
          a[i].serviceId != b[i].serviceId) {
        return false;
      }
    }
    return true;
  }

  /// Notes an interaction: the strip shows, and the
  /// hide timer restarts — the mirror of the stock
  /// controls' show-and-fade (see the library comment).
  void _poke() {
    if (!_visible) {
      setState(() {
        _visible = true;
        _now = DateTime.now();
      });
      _ensureProgrammes();
      _scrollToCurrent();
    }
    _hideTimer?.cancel();
    _hideTimer = Timer(_hoverDuration, () {
      if (mounted) setState(() => _visible = false);
    });
  }

  /// The header's close button: the strip goes at
  /// once, ahead of its timer.
  void _hideNow() {
    _hideTimer?.cancel();
    if (_visible) setState(() => _visible = false);
  }

  /// Asks every channel for its programme, unless the
  /// standing answer is still fresh (see
  /// [channelStripProgrammesStale]). A resolution in
  /// flight is not doubled, and a fresh attempt follows
  /// a failed one only after a breath — the poke that
  /// raises the strip fires for every pointer move over
  /// the picture, and a guide that answers nothing must
  /// not be asked again on each of them. A channel
  /// change bypasses the breath: its programmes are
  /// not the standing ones at all.
  void _ensureProgrammes() {
    if (_resolving) return;
    final channelsChanged = !_sameChannels(_resolvedChannels, widget.channels);
    final now = DateTime.now();
    if (!channelsChanged) {
      if (!channelStripProgrammesStale(_programmes, now)) return;
      final last = _lastResolveAt;
      if (last != null && now.difference(last) < const Duration(seconds: 2)) {
        return;
      }
    }
    _resolving = true;
    _lastResolveAt = now;
    final ticket = ++_resolveTicket;
    final channels = widget.channels;
    Future.wait<PlayerLiveProgramme?>([
      for (final channel in channels) _askProgramme(channel),
    ]).then((results) {
      _resolving = false;
      if (!mounted || ticket != _resolveTicket) return;
      setState(() {
        _programmes = results;
        _resolvedChannels = channels;
        _now = DateTime.now();
      });
    });
  }

  /// One channel's programme query, its failure read
  /// as no programme: a card must never take the strip
  /// down with it.
  Future<PlayerLiveProgramme?> _askProgramme(PlayerStripChannel channel) async {
    final query = channel.programmeQuery;
    if (query == null) return null;
    try {
      return await query();
    } catch (_) {
      return null;
    }
  }

  /// Brings the watched channel's card to the strip's
  /// leading edge, once the row has been laid out.
  void _scrollToCurrent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(
        channelStripScrollOffsetFor(
          index: widget.currentIndex,
          maxScrollExtent: _scrollController.position.maxScrollExtent,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final clearance = _bottomClearance(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _poke(),
      onPointerMove: (_) => _poke(),
      onPointerHover: (_) => _poke(),
      child: SizedBox.expand(
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: clearance,
              child: _visible
                  ? _buildStrip(context)
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  /// How far the strip stands above the picture's
  /// bottom edge, and the controls' hover duration
  /// noted on the way: the controls theme resolved the
  /// chapter ticks' way — the Material data on Android
  /// and iOS, the desktop data elsewhere, each in its
  /// fullscreen form while the video is fullscreen —
  /// and the policy's clearance for that geometry (see
  /// player_channel_strip_policy).
  double _bottomClearance(BuildContext context) {
    final platform = Theme.of(context).platform;
    final fullscreen = isFullscreen(context);
    final themePadding = fullscreen
        ? MediaQuery.of(context).padding
        : EdgeInsets.zero;
    if (platform == TargetPlatform.android || platform == TargetPlatform.iOS) {
      final themeWidget = MaterialVideoControlsTheme.maybeOf(context);
      final data = fullscreen
          ? (themeWidget?.fullscreen ??
                kDefaultMaterialVideoControlsThemeDataFullscreen)
          : (themeWidget?.normal ?? kDefaultMaterialVideoControlsThemeData);
      _hoverDuration = data.controlsHoverDuration;
      return materialChannelStripBottomClearance(
        columnPaddingBottom: (data.padding ?? themePadding).bottom,
        seekBarMarginBottom: data.seekBarMargin.bottom,
        seekBarContainerHeight: data.seekBarContainerHeight,
        bottomButtonBarMarginBottom: data.bottomButtonBarMargin.bottom,
        buttonBarHeight: data.buttonBarHeight,
      );
    }
    final themeWidget = MaterialDesktopVideoControlsTheme.maybeOf(context);
    final data = fullscreen
        ? (themeWidget?.fullscreen ??
              kDefaultMaterialDesktopVideoControlsThemeDataFullscreen)
        : (themeWidget?.normal ?? kDefaultMaterialDesktopVideoControlsThemeData);
    _hoverDuration = data.controlsHoverDuration;
    return desktopChannelStripBottomClearance(
      columnPaddingBottom: (data.padding ?? themePadding).bottom,
      seekBarMarginBottom: data.seekBarMargin.bottom,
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

  /// The strip itself: its header and the row of
  /// cards, on the dark band the player's other
  /// overlays use.
  Widget _buildStrip(BuildContext context) {
    final unit = widget.reg;
    final displays = unit == null
        ? const <PlayerStripDisplay>[]
        : _resolveDisplays(ref, unit);
    return Container(
      color: Colors.black87,
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(context),
          const SizedBox(height: 6),
          SizedBox(
            height: channelStripCardHeight,
            child: ListView.builder(
              controller: _scrollController,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: channelStripListPadding,
              ),
              itemCount: widget.channels.length,
              itemBuilder: (context, i) => _buildCard(
                context,
                i,
                unit == null
                    ? (channelNumber: null, logoBytes: null)
                    : displays[i],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The strip's header: the 今 / 次 switch, the
  /// strip's name, the band's label, and the close
  /// button the reference strip carries.
  Widget _buildHeader(BuildContext context) {
    final bandLabel = channelStripBandLabel(_bandType());
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: channelStripListPadding),
      child: Row(
        children: [
          _modePill(ChannelStripProgrammeMode.current, '今'),
          const SizedBox(width: 4),
          _modePill(ChannelStripProgrammeMode.next, '次'),
          const SizedBox(width: 10),
          const Text(
            '全チャンネル番組表',
            style: TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (bandLabel != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                bandLabel,
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
          ],
          const Spacer(),
          IconButton(
            tooltip: '閉じる',
            icon: const Icon(Icons.close, size: 18),
            color: Colors.white,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: _hideNow,
          ),
        ],
      ),
    );
  }

  /// One side of the 今 / 次 switch: filled while it
  /// is the mode in force, an outline otherwise.
  Widget _modePill(ChannelStripProgrammeMode mode, String label) {
    final selected = _mode == mode;
    return Material(
      color: selected ? Colors.white : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _mode = mode),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white54),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.black : Colors.white70,
            ),
          ),
        ),
      ),
    );
  }

  /// The band the strip covers, for its header label:
  /// the watched channel's band — every channel of the
  /// strip shares it — or the first channel that
  /// carries a recognisable one.
  int? _bandType() {
    final channels = widget.channels;
    if (channels.isEmpty) return null;
    final current =
        widget.currentIndex >= 0 && widget.currentIndex < channels.length
        ? channels[widget.currentIndex].broadcastingType
        : null;
    if (channelStripBandLabel(current) != null) return current;
    for (final channel in channels) {
      if (channelStripBandLabel(channel.broadcastingType) != null) {
        return channel.broadcastingType;
      }
    }
    return current;
  }

  /// One channel's card: the identity row (logo,
  /// number, name), the programme the mode in force
  /// picks, its span, and the progress track — the
  /// programme on air filling it, the next programme
  /// leaving it empty. The watched channel's card
  /// carries the highlight. Every card is the same
  /// size, resolved or not (see the policy).
  Widget _buildCard(
    BuildContext context,
    int index,
    PlayerStripDisplay display,
  ) {
    final channel = widget.channels[index];
    final current = index == widget.currentIndex;
    final programmes = _programmes;
    final programme = programmes != null && index < programmes.length
        ? programmes[index]
        : null;
    final card = stripCardProgramme(programme, _mode);
    final progress =
        _mode == ChannelStripProgrammeMode.current &&
            card.start != null &&
            card.end != null
        ? liveProgrammeProgress(start: card.start!, end: card.end!, now: _now)
        : null;
    return Padding(
      padding: const EdgeInsets.only(right: channelStripCardSpacing),
      child: SizedBox(
        width: channelStripCardWidth,
        child: Material(
          key: ValueKey('channel-strip-card-$index'),
          color: current
              ? channelStripCurrentCardColor
              : const Color(0x1FFFFFFF),
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: widget.enabled ? () => widget.onSelect(index) : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 8, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildIdentityRow(display, channel.name),
                  const SizedBox(height: 5),
                  SizedBox(
                    height: 36,
                    child: Text(
                      card.title ?? '',
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: 3),
                  SizedBox(
                    height: 16,
                    child: Text(
                      stripCardTimeLabel(card.start, card.end),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  const Spacer(),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: progress ?? 0,
                      minHeight: 3,
                      backgroundColor: Colors.white24,
                      color: channelStripProgressColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A card's identity row: the station logo, the
  /// channel number in its dark label, and the channel
  /// name. The logo slot keeps its width when no logo
  /// paints, so every card's name starts at the same
  /// edge — the channel panel's fixed-column way.
  Widget _buildIdentityRow(PlayerStripDisplay display, String name) {
    return Row(
      children: [
        SizedBox(
          width: 38,
          height: 18,
          child: display.logoBytes == null
              ? null
              : Image.memory(
                  Uint8List.fromList(display.logoBytes!),
                  fit: BoxFit.contain,
                  alignment: Alignment.centerLeft,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
        ),
        if (display.channelNumber != null) ...[
          const SizedBox(width: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.black45,
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              torneChannelNumberText(display.channelNumber!),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            name,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  /// Resolves each channel's number and logo from the
  /// unit's channel lists and logo maps, the channel
  /// panel's way (see PlayerChannelPanel): matched on
  /// the service id the channel carries, the number the
  /// channel list's own entry carries. A band's lists
  /// and logos are only watched when a channel of the
  /// band is actually listed. A channel with no
  /// broadcast identity, or one the loaded lists do not
  /// carry, resolves to an empty display.
  List<PlayerStripDisplay> _resolveDisplays(
    WidgetRef ref,
    RegisteredNasne reg,
  ) {
    bool hasBand(int type) =>
        widget.channels.any((c) => c.broadcastingType == type);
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
      for (final channel in widget.channels)
        _displayFor(channel, lists, logoMaps),
    ];
  }

  /// One channel's display out of the loaded [lists]
  /// and [logoMaps] (see [_resolveDisplays]).
  PlayerStripDisplay _displayFor(
    PlayerStripChannel channel,
    Map<int, List<Channel>> lists,
    Map<int, Map<int, List<int>>> logoMaps,
  ) {
    final type = channel.broadcastingType;
    final serviceId = channel.serviceId;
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
}
