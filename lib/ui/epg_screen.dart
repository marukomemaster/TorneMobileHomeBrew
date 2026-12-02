/// Programme guide screen (plan 21): the channel x time grid for
/// terrestrial broadcasts, in the official torne layout style —
/// channels as columns, time flowing downwards, one day at a time.
/// Data comes from MetadataService.getProgrammeGuide (the EPGGet
/// dataset behind the MetadataService boundary, plan 12.8); the
/// screen only slices and renders it.
///
/// Plan 86 (plan 85 item 8): the app bar gains a programme
/// search entry point (epg_search_screen), which searches the
/// same held dataset by keyword and genre; its results open
/// the shared event detail dialog ([showEpgEventDetail]).
///
/// A right click (desktop) or a long press (touch) on an
/// event tile opens that programme's menu — 番組情報を見る /
/// 視聴する / 録画, with 録画解除 in place of 録画 for a
/// programme that already has a reservation — the official
/// app's shape (owner request 2026-11-27, extended
/// 2026-11-28; see epg_menu_policy.dart for which items a
/// programme gets). The menu is the search results' row
/// menu's kin: an observing pointer listener over the tile,
/// a right click answered at once and a touch hold timed
/// from the same listener, and showMenu at the press point.
/// 録画 opens the repeat sheet first (owner request
/// 2026-11-29; see epg_repeat_policy.dart): 一回録画 runs
/// the shared guide-event create (see recordGuideEvent)
/// and reports its outcome with that path's wording, and
/// a repeat registers the auto record rule the choice
/// generates. The un-reservation runs the detail
/// dialog's delete flow (plan 124). A programme that has
/// already ended offers no menu at all: the detail dialog
/// offers it no reservation either, and there is nothing
/// else for the menu to carry.
///
/// The grid runs continuously through every day the
/// guide holds (owner request 2026-11-29): scrolling
/// down past a day's end runs straight into the next
/// day, and the day selector is a jump to a day, its
/// highlight following the scroll. See
/// epg_continuous_policy.dart for the span's arithmetic.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/auto_record_providers.dart';
import '../app/providers.dart';
import '../app/state.dart';
import '../app/bs_epg_providers.dart';
import '../app/cs_epg_providers.dart';
import '../core/core.dart';
import 'channel_visibility.dart';
import 'epg_continuous_policy.dart';
import 'epg_genre.dart';
import 'epg_layout_policy.dart';
import 'epg_menu_policy.dart';
import 'epg_onair_policy.dart';
import 'epg_repeat_policy.dart';
import 'epg_reserved.dart';
import 'epg_search_screen.dart';
import 'epg_torne_policy.dart';
import 'epg_zoom_policy.dart';
import 'error_messages.dart';
import 'format.dart';
import 'live_screen.dart';
import 'player_record_policy.dart';
import 'schedule_form.dart';
import 'epg_subchannel_visibility.dart';
import 'torne_style_policy.dart';
import 'tv_focus.dart';
import 'widgets.dart';

/// The grid's vertical scale — pixels per broadcast
/// minute — is the viewer's zoom (epg_zoom_policy.dart)
/// over the base density; it is threaded down from the
/// screen, never a constant, so a pinch re-densifies the
/// whole grid at once. The channel column width is
/// threaded the same way (epg_layout_policy.dart): it
/// is the width the current viewport gives a column,
/// not a constant, so a narrow phone fits its three
/// columns and the snap below settles on their edges.
const double _rulerWidth = 40;
const double _headerHeight = 54;

/// Scroll physics that always settles with the grid aligned to a
/// channel-column boundary. Without it the horizontal scroll can
/// rest a few pixels into a column, leaving the leftmost visible
/// column clipped by the viewport edge (its start-time labels lose
/// their first glyph, plan 22).
class _ChannelSnapPhysics extends ScrollPhysics {
  const _ChannelSnapPhysics({super.parent, required this.channelWidth});

  /// The width of one channel column at this layout
  /// (epg_layout_policy.dart).
  final double channelWidth;

  @override
  _ChannelSnapPhysics applyTo(ScrollPhysics? ancestor) => _ChannelSnapPhysics(
    parent: buildParent(ancestor),
    channelWidth: channelWidth,
  );

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final double nearest =
        ((position.pixels / channelWidth).round() * channelWidth).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
    if (velocity.abs() < tolerance.velocity &&
        (position.pixels - nearest).abs() < tolerance.distance) {
      // Already at rest on a boundary: defer to the parent physics,
      // whose simulation is null in this state, so the position goes
      // idle. Returning another spring simulation here would loop
      // forever: BallisticScrollActivity re-enters goBallistic(0) when
      // its simulation completes, so a degenerate start == end spring
      // is recreated endlessly, the position never goes idle, and
      // pointer input to the grid stops being delivered (plan 23).
      return super.createBallisticSimulation(position, velocity);
    }
    if (velocity.abs() < tolerance.velocity) {
      // Slow or finished drag: settle to the nearest boundary.
      return ScrollSpringSimulation(
        spring,
        position.pixels,
        nearest,
        velocity,
        tolerance: tolerance,
      );
    }
    // Fling: continue to the next boundary in the fling direction.
    final double target = velocity > 0
        ? (position.pixels / channelWidth).ceil() * channelWidth
        : (position.pixels / channelWidth).floor() * channelWidth;
    if (target == position.pixels) {
      return super.createBallisticSimulation(position, velocity);
    }
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
      velocity,
      tolerance: tolerance,
    );
  }
}

/// Scroll behaviour for the programme guide: on top of the
/// default drag devices, a pressed mouse button also drags, so
/// desktop users can pull scrollable parts of this screen
/// around the way touch users swipe them (5ch request,
/// 2026-11-21). Applied only around the guide body of this
/// screen; the rest of the app keeps the standard desktop
/// behaviour. The grid itself is the exception: it overrides
/// this with [_EpgGridScrollBehavior] and takes its drags
/// through [_GuideGridScroll], so that one drag can move both
/// axes at once. Event tiles still take plain clicks: the
/// gesture arena only turns a press into a drag once it moves
/// past the slop, so a click that does not move lands on the
/// tile exactly as before.
class _EpgScrollBehavior extends MaterialScrollBehavior {
  const _EpgScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
  };
}

/// Scroll behaviour for the guide grid subtree: no drag devices
/// at all. [_GuideGridScroll] drives both of the grid's scroll
/// positions from one pan recogniser; the scroll views' own
/// drag recognisers must stay out of the gesture arena
/// entirely, or they would lock each drag to a single axis
/// again.
class _EpgGridScrollBehavior extends MaterialScrollBehavior {
  const _EpgGridScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{};
}

/// The guide grid: the horizontal channel scroll view around
/// the vertical day grid, with drags driven by a single pan
/// recogniser instead of the two scroll views' own drag
/// recognisers.
///
/// A horizontal and a vertical drag recogniser in the same
/// gesture arena lock a drag to whichever axis crosses the
/// touch slop first, so a diagonal pull only ever scrolled one
/// way (reported from the Windows build, 2026-11-21: start
/// pulling vertically and only vertical moves, start
/// horizontally and only horizontal moves). Here the grid
/// subtree's [ScrollConfiguration] offers no drag devices (see
/// [_EpgGridScrollBehavior]), and one [PanGestureRecognizer]
/// forwards every update to both scroll positions through the
/// same hold/drag/end hand-off [Scrollable] itself uses — the
/// arrangement the framework's two-dimensional scrolling uses
/// for DiagonalDragBehavior.free. Each position keeps its own
/// physics, so a released fling still settles the channel axis
/// on a column boundary, the time ruler stays in step through
/// the existing controller link, and plain clicks still land
/// on the event tiles: the pan recogniser only claims a press
/// once it moves past the slop.
///
/// A two-finger pinch zooms the grid's vertical density
/// (owner request 2026-11-28, the official app's gesture):
/// an observing [Listener] — never in the gesture arena, so
/// it cannot disturb the pan or the tiles — watches the
/// pointers over the grid; when a second pointer lands, the
/// pinch takes over (any scroll drag in flight is cancelled)
/// and the finger distance drives the zoom scale, reported
/// through [onZoomChanged]. The scroll stays anchored on
/// the broadcast minute under the fingers: the minute at
/// the pinch's start focal point is re-placed under the
/// focal point at the new density once the rebuild lands.
/// One finger alone never zooms — the pan above owns it.
class _GuideGridScroll extends StatefulWidget {
  const _GuideGridScroll({
    required this.gridController,
    required this.bodyController,
    required this.zoomScale,
    required this.channelWidth,
    required this.onZoomChanged,
    required this.onZoomEnded,
    required this.child,
  });

  /// Horizontal (channel axis) scroll of the grid.
  final ScrollController gridController;

  /// Vertical (time axis) scroll of the day grid.
  final ScrollController bodyController;

  /// The width of one channel column at this layout:
  /// the snap physics settles on its boundaries.
  final double channelWidth;

  /// The grid's current zoom scale (epg_zoom_policy.dart).
  final double zoomScale;

  /// A pinch moved: the scale it asks for. The screen
  /// holds the scale while the pinch runs and persists it
  /// when the pinch ends ([onZoomEnded]).
  final ValueChanged<double> onZoomChanged;

  /// The pinch ended: the scale it settled on.
  final ValueChanged<double> onZoomEnded;

  final Widget child;

  @override
  State<_GuideGridScroll> createState() => _GuideGridScrollState();
}

class _GuideGridScrollState extends State<_GuideGridScroll> {
  Drag? _horizontalDrag;
  Drag? _verticalDrag;
  ScrollHoldController? _horizontalHold;
  ScrollHoldController? _verticalHold;

  /// The pointers currently down over the grid, by pointer
  /// id, in this widget's local coordinates: the pinch
  /// watch. Two entries make a pinch.
  final Map<int, Offset> _pointers = {};

  /// A pinch is running: the pan handlers stand down (the
  /// drag they were driving was cancelled as it began).
  bool _pinching = false;

  /// The zoom scale when the running pinch began.
  double _pinchStartScale = 1;

  /// The distance between the two fingers when the running
  /// pinch began; the scale grows with the distance's
  /// ratio to this.
  double _pinchStartDistance = 0;

  /// The content offset (in start-scale pixels) of the
  /// broadcast minute under the fingers when the pinch
  /// began — the anchor the scroll is re-placed on as the
  /// density changes.
  double _pinchAnchorContentY = 0;

  /// The vertical scroll offset the anchor asks for,
  /// applied after the zoom's rebuild settles (the scroll
  /// extents are the old density's until then).
  double? _pendingBodyTarget;
  bool _anchorJumpQueued = false;

  ScrollPosition? get _horizontalPosition =>
      widget.gridController.hasClients ? widget.gridController.position : null;

  ScrollPosition? get _verticalPosition =>
      widget.bodyController.hasClients ? widget.bodyController.position : null;

  @override
  void dispose() {
    _horizontalHold?.cancel();
    _horizontalDrag?.cancel();
    _verticalHold?.cancel();
    _verticalDrag?.cancel();
    super.dispose();
  }

  void _disposeHorizontalHold() => _horizontalHold = null;

  void _disposeVerticalHold() => _verticalHold = null;

  void _disposeHorizontalDrag() => _horizontalDrag = null;

  void _disposeVerticalDrag() => _verticalDrag = null;

  // The handlers below mirror ScrollableState's touch handlers,
  // once per axis: hold on down, drag on start, and the drag
  // hand-off disposes the hold on its own.
  void _handleDragDown(DragDownDetails details) {
    _horizontalHold = _horizontalPosition?.hold(_disposeHorizontalHold);
    _verticalHold = _verticalPosition?.hold(_disposeVerticalHold);
  }

  void _handleDragStart(DragStartDetails details) {
    final horizontal = _horizontalPosition;
    if (horizontal != null) {
      _horizontalDrag = horizontal.drag(details, _disposeHorizontalDrag);
    }
    if (_horizontalHold != null) _disposeHorizontalHold();
    final vertical = _verticalPosition;
    if (vertical != null) {
      _verticalDrag = vertical.drag(details, _disposeVerticalDrag);
    }
    if (_verticalHold != null) _disposeVerticalHold();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    // A pinch owns the pointers while it runs; its first
    // finger's pan tail must not scroll underneath it.
    if (_pinching) return;
    // ScrollDragController reads primaryDelta, so each axis
    // gets the pan delta projected onto it, as the framework's
    // two-dimensional scrollable does.
    _horizontalDrag?.update(
      DragUpdateDetails(
        sourceTimeStamp: details.sourceTimeStamp,
        delta: Offset(details.delta.dx, 0.0),
        primaryDelta: details.delta.dx,
        globalPosition: details.globalPosition,
        localPosition: details.localPosition,
      ),
    );
    _verticalDrag?.update(
      DragUpdateDetails(
        sourceTimeStamp: details.sourceTimeStamp,
        delta: Offset(0.0, details.delta.dy),
        primaryDelta: details.delta.dy,
        globalPosition: details.globalPosition,
        localPosition: details.localPosition,
      ),
    );
  }

  void _handleDragEnd(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond;
    _horizontalDrag?.end(
      DragEndDetails(
        velocity: Velocity(pixelsPerSecond: Offset(velocity.dx, 0.0)),
        primaryVelocity: velocity.dx,
      ),
    );
    _verticalDrag?.end(
      DragEndDetails(
        velocity: Velocity(pixelsPerSecond: Offset(0.0, velocity.dy)),
        primaryVelocity: velocity.dy,
      ),
    );
  }

  void _handleDragCancel() {
    _horizontalHold?.cancel();
    _horizontalDrag?.cancel();
    _verticalHold?.cancel();
    _verticalDrag?.cancel();
  }

  // The pinch watch: an observing listener's handlers.
  // They only ever read the pointers and drive the zoom;
  // nothing here takes an event away from the pan or the
  // tiles.

  void _handlePointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 2) _beginPinch();
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;
    _pointers[event.pointer] = event.localPosition;
    if (_pinching && _pointers.length == 2) _updatePinch();
  }

  void _handlePointerEnd(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_pinching && _pointers.length < 2) {
      _pinching = false;
      widget.onZoomEnded(widget.zoomScale);
    }
  }

  /// The second finger landed: the pinch takes over from
  /// whatever the first finger was doing (a scroll drag in
  /// flight is cancelled, so its release cannot fling),
  /// and the anchor is fixed — the broadcast minute under
  /// the fingers, in the density of this moment.
  void _beginPinch() {
    final points = _pointers.values.toList();
    _pinchStartDistance = (points[0] - points[1]).distance;
    _pinchStartScale = widget.zoomScale;
    final focal = (points[0] + points[1]) / 2;
    // The day grid's viewport starts below the channel
    // header, so the focal point's place inside it is its
    // distance from there.
    _pinchAnchorContentY =
        (_verticalPosition?.pixels ?? 0) + (focal.dy - _headerHeight);
    _pinching = true;
    _handleDragCancel();
  }

  /// A finger moved mid-pinch: the finger distance's
  /// growth over its starting distance is the zoom, and
  /// the anchor minute is re-placed under the fingers at
  /// the new density.
  void _updatePinch() {
    final points = _pointers.values.toList();
    final distance = (points[0] - points[1]).distance;
    if (_pinchStartDistance <= 0) return;
    final scale = clampEpgZoomScale(
      _pinchStartScale * distance / _pinchStartDistance,
    );
    if ((scale - widget.zoomScale).abs() > 0.001) {
      widget.onZoomChanged(scale);
    }
    final focal = (points[0] + points[1]) / 2;
    final ratio =
        epgPxPerMinuteForScale(scale) /
        epgPxPerMinuteForScale(_pinchStartScale);
    _pendingBodyTarget =
        _pinchAnchorContentY * ratio - (focal.dy - _headerHeight);
    _queueAnchorJump();
  }

  /// Applies the anchor's scroll offset once the zoom's
  /// rebuild has settled: until then the scroll position's
  /// extents are still the old density's, and a jump would
  /// clamp against them.
  void _queueAnchorJump() {
    if (_anchorJumpQueued) return;
    _anchorJumpQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _anchorJumpQueued = false;
      final target = _pendingBodyTarget;
      _pendingBodyTarget = null;
      final position = _verticalPosition;
      if (target == null || position == null || !mounted) return;
      position.jumpTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerEnd,
      onPointerCancel: _handlePointerEnd,
      child: RawGestureDetector(
      gestures: <Type, GestureRecognizerFactory>{
        PanGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
              () => PanGestureRecognizer(
                supportedDevices: const <PointerDeviceKind>{
                  PointerDeviceKind.touch,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.stylus,
                  PointerDeviceKind.invertedStylus,
                  PointerDeviceKind.trackpad,
                  PointerDeviceKind.unknown,
                },
              ),
              (PanGestureRecognizer instance) {
                instance
                  ..onDown = _handleDragDown
                  ..onStart = _handleDragStart
                  ..onUpdate = _handleDragUpdate
                  ..onEnd = _handleDragEnd
                  ..onCancel = _handleDragCancel
                  ..dragStartBehavior = DragStartBehavior.start
                  ..velocityTrackerBuilder = ScrollConfiguration.of(context)
                      .velocityTrackerBuilder(context)
                  ..gestureSettings = MediaQuery.maybeGestureSettingsOf(
                    context,
                  );
              },
            ),
      },
      child: ScrollConfiguration(
        behavior: const _EpgGridScrollBehavior(),
        child: SingleChildScrollView(
          controller: widget.gridController,
          scrollDirection: Axis.horizontal,
          physics: _ChannelSnapPhysics(channelWidth: widget.channelWidth),
          child: widget.child,
        ),
      ),
      ),
    );
  }
}

class EpgScreen extends ConsumerStatefulWidget {
  const EpgScreen({super.key});

  @override
  ConsumerState<EpgScreen> createState() => _EpgScreenState();
}

class _EpgScreenState extends ConsumerState<EpgScreen> {
  /// Selected day as a JST calendar date (stored as a UTC-midnight
  /// DateTime of the JST date fields, like format.dart's helpers).
  DateTime? _selectedDay;
  bool _scrolledToNow = false;
  int _selectedBand = terrestrialBroadcastingType;

  /// The zoom scale while a pinch is running: the pinch
  /// drives the grid's density live through this, and the
  /// settled scale goes to the persisted setting
  /// (epgZoomProvider) when the pinch ends — so the
  /// key-value store sees one write per pinch, not one
  /// per finger move.
  double? _pinchZoomScale;

  final _rulerController = ScrollController();
  final _bodyController = ScrollController();
  final _gridController = ScrollController();
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _link(_rulerController, _bodyController);
    _link(_bodyController, _rulerController);
  }

  void _link(ScrollController from, ScrollController to) {
    from.addListener(() {
      if (_syncing || !to.hasClients) return;
      _syncing = true;
      if ((to.offset - from.offset).abs() > 0.5) to.jumpTo(from.offset);
      _syncing = false;
    });
  }

  @override
  void dispose() {
    _rulerController.dispose();
    _bodyController.dispose();
    _gridController.dispose();
    super.dispose();
  }

  /// The JST calendar date (as UTC fields) containing [instant].
  static DateTime _jstDateOf(DateTime instant) {
    final jst = instant.toUtc().add(const Duration(hours: 9));
    return DateTime.utc(jst.year, jst.month, jst.day);
  }

  /// Invalidates the selected band's guide providers. A
  /// refresh also drops the band's channel logos; the
  /// error retry leaves logos alone, as it always has.
  void _invalidateBandGuide(RegisteredNasne reg, {required bool refresh}) {
    switch (_selectedBand) {
      case bsBroadcastingType:
        ref.invalidate(bsChannelsProvider(reg));
        ref.invalidate(bsEpgGuideProvider(reg));
        if (refresh) ref.invalidate(bsChannelLogosProvider(reg));
      case csBroadcastingType:
        ref.invalidate(csChannelsProvider(reg));
        ref.invalidate(csEpgGuideProvider(reg));
        if (refresh) ref.invalidate(csChannelLogosProvider(reg));
      default:
        ref.invalidate(epgGuideProvider(reg));
        if (refresh) ref.invalidate(channelLogosProvider(reg));
    }
  }

  /// The instant a JST calendar date starts.
  static DateTime _jstDayStart(DateTime jstDate) =>
      jstDate.subtract(const Duration(hours: 9));

  /// Records a guide tile's programme from its menu:
  /// the repeat sheet first (see
  /// recordGuideEventWithRepeatChoice) — 一回録画 runs
  /// the shared guide-event create and reports its
  /// outcome in that path's wording, a repeat registers
  /// the auto record rule the choice generates.
  Future<void> _recordEvent(
    RegisteredNasne reg,
    Channel channel,
    String channelName,
    EpgEvent event,
  ) async {
    await recordGuideEventWithRepeatChoice(
      context,
      ref: ref,
      reg: reg,
      channel: channel,
      channelName: channelName,
      event: event,
    );
  }

  @override
  Widget build(BuildContext context) {
    final reg = ref.watch(selectedRegistrationProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('番組表'),
        actions: [
          if (reg != null)
            IconButton(
              icon: const Icon(Icons.search),
              tooltip: '番組検索',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EpgSearchScreen(reg: reg),
                ),
              ),
            ),
          if (reg != null)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: '更新',
              onPressed: () {
                ref.invalidate(schedulesProvider(reg));
                _invalidateBandGuide(reg, refresh: true);
              },
            ),
        ],
      ),
      body: reg == null
          ? NoDeviceView(
              onRegister: () =>
                  ref.read(tabIndexProvider.notifier).select(AppTabs.settings),
            )
          : ScrollConfiguration(
              behavior: const _EpgScrollBehavior(),
              child: _buildBandGuide(reg),
            ),
    );
  }

  Widget _buildBandGuide(RegisteredNasne reg) {
    final guideAsync = switch (_selectedBand) {
      bsBroadcastingType => ref.watch(bsEpgGuideProvider(reg)),
      csBroadcastingType => ref.watch(csEpgGuideProvider(reg)),
      _ => ref.watch(epgGuideProvider(reg)),
    };
    // Every band fetches its logos from the unit (CS
    // measured 2026-12-02, see cs_epg_providers.dart).
    final logos = switch (_selectedBand) {
      bsBroadcastingType =>
        ref.watch(bsChannelLogosProvider(reg)).value ??
            const <int, List<int>>{},
      csBroadcastingType =>
        ref.watch(csChannelLogosProvider(reg)).value ??
            const <int, List<int>>{},
      _ =>
        ref.watch(channelLogosProvider(reg)).value ?? const <int, List<int>>{},
    };
    // Reserved marking (plan 120): the same reservation list the
    // schedules tab shows, shared through schedulesProvider, so a
    // reservation created or deleted anywhere — including from
    // this guide — repaints the grid when the provider is
    // invalidated. While the list is loading or failed the guide
    // simply shows no frames; it never blocks on it.
    final reservedIndex = EpgReservedIndex.fromSchedules(
      ref.watch(schedulesProvider(reg)).value ?? const <RecordSchedule>[],
    );
    final zoomSetting = ref.watch(epgZoomProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment<int>(
                value: terrestrialBroadcastingType,
                label: Text('地デジ'),
              ),
              ButtonSegment<int>(value: bsBroadcastingType, label: Text('BS')),
              ButtonSegment<int>(value: csBroadcastingType, label: Text('CS')),
            ],
            selected: {_selectedBand},
            onSelectionChanged: (selection) => setState(() {
              _selectedBand = selection.first;
              _scrolledToNow = false;
            }),
          ),
        ),
        Expanded(
          child: guideAsync.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(
              message: userMessageForError(e),
              onRetry: () {
                ref.invalidate(schedulesProvider(reg));
                _invalidateBandGuide(reg, refresh: false);
              },
            ),
            data: (guide) => _GuideView(
              reg: reg,
              reservedIndex: reservedIndex,
              // The torne-style guide (epg_torne_policy.dart):
              // the rainbow ruler and the pastel tiles ride
              // along only where the reskin is in force.
              torne: ref.watch(torneStyleProvider),
              // The viewer's not-watched channels drop out of
              // the guide as they do from the live list (owner
              // request 2026-11-26): the column itself goes,
              // not just its events.
              guide: guideWithHiddenChannels(
                guideWithSubchannelSetting(
                  guide,
                  ref.watch(showSubchannelsProvider),
                ),
                ref.watch(hiddenChannelsProvider),
              ),
              hiddenGenres: ref.watch(hiddenEpgGenresProvider),
              onWatchEvent: (channel) => openLiveChannelForEpg(
                context,
                ref,
                reg: reg,
                channel: channel,
              ),
              onDeleteReserved: (schedule) =>
                  deleteScheduleAndInvalidate(ref, reg, schedule),
              onRecordEvent: (channel, channelName, event) =>
                  _recordEvent(reg, channel, channelName, event),
              logos: logos,
              selectedDay: _selectedDay,
              // The day follows the scroll as much as the
              // selector: the view reports the day at the
              // top of the viewport through the same
              // callback, so selecting here never re-arms
              // the initial positioning — the view itself
              // jumps when a day is picked (see _GuideView).
              onSelectDay: (day) => setState(() => _selectedDay = day),
              rulerController: _rulerController,
              bodyController: _bodyController,
              gridController: _gridController,
              scrolledToNow: _scrolledToNow,
              onScrolledToNow: () => _scrolledToNow = true,
              // A pinch in flight and a stored scale are
              // fixed scales; an untouched guide passes
              // null and opens at its viewport's default
              // (epg_zoom_policy.dart).
              fixedZoomScale:
                  _pinchZoomScale ?? (zoomSetting.isStored
                      ? zoomSetting.scale
                      : null),
              onZoomChanged: (scale) =>
                  setState(() => _pinchZoomScale = scale),
              onZoomEnded: (scale) {
                setState(() => _pinchZoomScale = null);
                unawaited(ref.read(epgZoomProvider.notifier).set(scale));
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// The guide's body: the day selector over the
/// continuous grid (owner request 2026-11-29). Every
/// day the guide holds is laid out in one span of time
/// (see epg_continuous_policy.dart); the selector no
/// longer switches days — it jumps to one, and its
/// highlight follows the day at the top of the viewport
/// while the viewer scrolls across the boundaries.
///
/// The view owns that day bookkeeping: it watches the
/// body scroll offset, reports the visible day upward
/// (the screen's selected day), and jumps when the
/// selected day is changed from outside — a chip tap —
/// to somewhere the scroll is not already showing.
class _GuideView extends StatefulWidget {
  const _GuideView({
    required this.reg,
    required this.reservedIndex,
    required this.torne,
    required this.guide,
    required this.hiddenGenres,
    required this.onWatchEvent,
    required this.onDeleteReserved,
    required this.onRecordEvent,
    required this.logos,
    required this.selectedDay,
    required this.onSelectDay,
    required this.rulerController,
    required this.bodyController,
    required this.gridController,
    required this.scrolledToNow,
    required this.onScrolledToNow,
    required this.fixedZoomScale,
    required this.onZoomChanged,
    required this.onZoomEnded,
  });

  final RegisteredNasne reg;

  /// Which events already have a reservation (plan 120).
  final EpgReservedIndex reservedIndex;

  /// Whether the torne-style guide paints (rainbow ruler,
  /// pastel tiles — epg_torne_policy.dart). Threaded from
  /// the screen, which reads the reskin gate; the TV and
  /// desktop editions never set it, so their grid is the
  /// classic one.
  final bool torne;
  final EpgGuide guide;

  /// Genres the viewer marked as not watched (plan 95):
  /// their tiles paint blank.
  final Set<int> hiddenGenres;

  /// Opens live viewing for a guide channel (plan 95);
  /// offered from the event detail while the event is on air.
  final void Function(Channel channel) onWatchEvent;

  /// Deletes the reservation covering a guide event
  /// (plan 124); wired by the screen to the device.
  final Future<void> Function(RecordSchedule schedule) onDeleteReserved;

  /// Records a guide event from its tile's menu (owner
  /// request 2026-11-27); wired by the screen to the
  /// repeat-choice record flow.
  final void Function(Channel channel, String channelName, EpgEvent event)
  onRecordEvent;
  final Map<int, List<int>> logos;

  /// The day the selector highlights: the screen's
  /// selected day, which this view keeps in step with
  /// the scroll (see onSelectDay) and jumps to when it
  /// is picked from the selector.
  final DateTime? selectedDay;

  /// Reports the selected day's changes — the viewer's
  /// chip picks, and the day the scroll arrives at.
  final ValueChanged<DateTime> onSelectDay;
  final ScrollController rulerController;
  final ScrollController bodyController;
  final ScrollController gridController;
  final bool scrolledToNow;
  final VoidCallback onScrolledToNow;

  /// The grid's zoom scale when it is fixed — a pinch
  /// in flight, or the viewer's stored scale (see
  /// EpgZoomSetting). Null while the guide is untouched:
  /// the grid then opens at its viewport's default
  /// (epgDefaultScaleForViewport).
  final double? fixedZoomScale;

  /// A pinch over the grid moved / ended (see
  /// _GuideGridScroll).
  final ValueChanged<double> onZoomChanged;
  final ValueChanged<double> onZoomEnded;

  @override
  State<_GuideView> createState() => _GuideViewState();
}

class _GuideViewState extends State<_GuideView> {
  /// The day at the top of the viewport, as an index
  /// into the current days: what the selector
  /// highlights. Follows the scroll (see
  /// [_onBodyScrolled]) and leads it on a jump.
  int _visibleDayIndex = 0;

  /// The days of the latest build, and the density it
  /// laid them out at: the scroll listener's arithmetic
  /// reads these, as it runs between builds.
  List<DateTime> _days = const [];
  double _pxPerMinute = epgBasePxPerMinute;

  /// The JST calendar days (as UTC-midnight dates, the
  /// screen's convention) the guide's span covers.
  static List<DateTime> _daysOf(EpgGuide guide) {
    final from = guide.from;
    final to = guide.to;
    if (from == null || to == null || guide.services.isEmpty) return const [];
    final firstDay = _EpgScreenState._jstDateOf(from);
    final lastDay = _EpgScreenState._jstDateOf(
      to.subtract(const Duration(seconds: 1)),
    );
    return [
      for (
        var d = firstDay;
        !d.isAfter(lastDay);
        d = d.add(const Duration(days: 1))
      )
        d,
    ];
  }

  @override
  void initState() {
    super.initState();
    _days = _daysOf(widget.guide);
    final today = _EpgScreenState._jstDateOf(DateTime.now());
    final initial = widget.selectedDay != null && _days.contains(widget.selectedDay)
        ? widget.selectedDay!
        : (_days.contains(today) ? today : (_days.isEmpty ? null : _days.first));
    _visibleDayIndex = initial == null ? 0 : _days.indexOf(initial);
    widget.bodyController.addListener(_onBodyScrolled);
  }

  @override
  void dispose() {
    widget.bodyController.removeListener(_onBodyScrolled);
    super.dispose();
  }

  /// The scroll moved: when it carries the viewport's
  /// top into another day, that day becomes the
  /// selected one — the selector's highlight follows,
  /// and the screen's selected day is told.
  void _onBodyScrolled() {
    if (!widget.bodyController.hasClients || _days.isEmpty) return;
    final index = epgVisibleDayIndex(
      scrollOffsetPx: widget.bodyController.offset,
      pxPerMinute: _pxPerMinute,
      dayCount: _days.length,
    );
    if (index == _visibleDayIndex) return;
    setState(() => _visibleDayIndex = index);
    widget.onSelectDay(_days[index]);
  }

  @override
  void didUpdateWidget(_GuideView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A day picked outside the scroll (the selector's
    // chips): jump the grid to it. The screen's echo of
    // this view's own scroll report carries the day the
    // viewport already shows — its index is the visible
    // one, so it asks for no jump.
    final selected = widget.selectedDay;
    if (selected == null || selected == oldWidget.selectedDay) return;
    final index = _days.indexOf(selected);
    if (index < 0 || index == _visibleDayIndex) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.bodyController.hasClients) return;
      final target = epgDayStartOffsetPx(
        dayIndex: index,
        pxPerMinute: _pxPerMinute,
      );
      widget.bodyController.jumpTo(
        target.clamp(
          widget.bodyController.position.minScrollExtent,
          widget.bodyController.position.maxScrollExtent,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final guide = widget.guide;
    final days = _daysOf(guide);
    _days = days;
    if (days.isEmpty) {
      return const Center(child: Text('番組データがありません。'));
    }
    if (_visibleDayIndex >= days.length) _visibleDayIndex = days.length - 1;
    final rangeStart = _EpgScreenState._jstDayStart(days.first);
    final totalMinutes = days.length * epgDayMinutes;
    final today = _EpgScreenState._jstDateOf(DateTime.now());

    return Column(
      children: [
        _DaySelector(
          days: days,
          selected: days[_visibleDayIndex],
          onSelect: widget.onSelectDay,
        ),
        const Divider(height: 1),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // The grid's own viewport: the row's width
              // less the time ruler and its divider, and
              // its full height. The column width and an
              // untouched guide's density are decided
              // from it (epg_layout_policy.dart,
              // epg_zoom_policy.dart).
              final gridWidth = math.max(
                0.0,
                constraints.maxWidth - _rulerWidth - 1,
              );
              final gridHeight = constraints.maxHeight;
              final columnWidth = epgChannelColumnWidth(gridWidth: gridWidth);
              final zoomScale =
                  widget.fixedZoomScale ??
                  epgDefaultScaleForViewport(
                    gridWidth: gridWidth,
                    gridHeight: gridHeight,
                  );
              final pxPerMinute = epgPxPerMinuteForScale(zoomScale);
              _pxPerMinute = pxPerMinute;

              // Initial position: the picked day's start
              // when one is picked, else one hour before
              // "now" when today is in the span.
              if (!widget.scrolledToNow) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || !widget.bodyController.hasClients) {
                    return;
                  }
                  final picked =
                      widget.selectedDay != null &&
                      days.contains(widget.selectedDay)
                      ? widget.selectedDay!
                      : null;
                  double? target;
                  if (picked != null && picked != today) {
                    target = epgDayStartOffsetPx(
                      dayIndex: days.indexOf(picked),
                      pxPerMinute: pxPerMinute,
                    );
                  } else if (days.contains(today)) {
                    final minutes =
                        DateTime.now().difference(rangeStart).inMinutes - 60;
                    target = math.max(0, minutes * pxPerMinute).toDouble();
                  }
                  if (target != null) {
                    // Clamp to the scrollable range: an
                    // out-of-range rest position leaves
                    // the grid in a corrected state that
                    // does not accept drags cleanly
                    // (plan 23).
                    widget.bodyController.jumpTo(
                      math.min(
                        target,
                        widget.bodyController.position.maxScrollExtent,
                      ),
                    );
                  }
                  widget.onScrolledToNow();
                });
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: _rulerWidth,
                    child: Column(
                      children: [
                        const SizedBox(height: _headerHeight),
                        Expanded(
                          child: _TimeRuler(
                            controller: widget.rulerController,
                            pxPerMinute: pxPerMinute,
                            dayCount: days.length,
                            rangeStart: rangeStart,
                            torne: widget.torne,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: _GuideGridScroll(
                      gridController: widget.gridController,
                      bodyController: widget.bodyController,
                      zoomScale: zoomScale,
                      channelWidth: columnWidth,
                      onZoomChanged: widget.onZoomChanged,
                      onZoomEnded: widget.onZoomEnded,
                      child: SizedBox(
                        width: columnWidth * guide.services.length,
                        child: Column(
                          children: [
                            _ChannelHeader(
                              services: guide.services,
                              logos: widget.logos,
                              columnWidth: columnWidth,
                              torne: widget.torne,
                            ),
                            Expanded(
                              child: _ContinuousGrid(
                                reg: widget.reg,
                                torne: widget.torne,
                                reservedIndex: widget.reservedIndex,
                                services: guide.services,
                                hiddenGenres: widget.hiddenGenres,
                                onWatchEvent: widget.onWatchEvent,
                                onDeleteReserved: widget.onDeleteReserved,
                                onRecordEvent: widget.onRecordEvent,
                                rangeStart: rangeStart,
                                totalMinutes: totalMinutes,
                                controller: widget.bodyController,
                                pxPerMinute: pxPerMinute,
                                columnWidth: columnWidth,
                                viewportPx: math.max(
                                  0.0,
                                  gridHeight - _headerHeight,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DaySelector extends StatelessWidget {
  const _DaySelector({
    required this.days,
    required this.selected,
    required this.onSelect,
  });

  final List<DateTime> days;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final today = _EpgScreenState._jstDateOf(DateTime.now());
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        children: [
          for (final day in days)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(
                  day == today
                      ? '今日 ${day.month}/${day.day}'
                      : '${day.month}/${day.day} (${formatWeekdayJst(day.add(const Duration(hours: 9)))})',
                ),
                selected: day == selected,
                onSelected: (_) => onSelect(day),
              ),
            ),
        ],
      ),
    );
  }
}

class _ChannelHeader extends StatelessWidget {
  const _ChannelHeader({
    required this.services,
    required this.logos,
    required this.columnWidth,
    required this.torne,
  });

  final List<EpgServiceGuide> services;
  final Map<int, List<int>> logos;

  /// The width of one channel column at this layout
  /// (epg_layout_policy.dart): the header cell over
  /// each grid column.
  final double columnWidth;

  /// Whether the torne style is in force: the header
  /// then carries the channel number chip beside the
  /// station logo (owner request 2026-12-02, the
  /// official guide's shape). The classic header is
  /// the logo over the name, as it has always been.
  final bool torne;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: _headerHeight,
      child: Row(
        children: [
          for (final service in services)
            SizedBox(
              width: columnWidth,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (torne)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (logos[service.channel.serviceId] != null) ...[
                            SizedBox(
                              height: 24,
                              child: Image.memory(
                                Uint8List.fromList(
                                  logos[service.channel.serviceId]!,
                                ),
                                fit: BoxFit.contain,
                              ),
                            ),
                            const SizedBox(width: 4),
                          ],
                          _ChannelNumberChip(
                            number: service.channel.channelNumber,
                          ),
                        ],
                      )
                    else if (logos[service.channel.serviceId] != null)
                      SizedBox(
                        height: 24,
                        child: Image.memory(
                          Uint8List.fromList(logos[service.channel.serviceId]!),
                          fit: BoxFit.contain,
                        ),
                      ),
                    Text(
                      service.channel.serviceName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The torne-style header's channel number chip (owner
/// request 2026-12-02): the channel list's own number —
/// the recorded / reservation rows' source — in a small
/// grey rounded box beside the station logo, the
/// official guide's shape. It shows on every band, CS
/// included, beside the logo where the unit serves one.
class _ChannelNumberChip extends StatelessWidget {
  const _ChannelNumberChip({required this.number});

  final int number;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        torneChannelNumberText(number),
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// The time ruler down the grid's left edge: one hour
/// label per hour of the continuous span, and at every
/// midnight the date joins it (owner request
/// 2026-11-29) — the boundary the scroll crosses is
/// named where it is crossed, in the ruler that never
/// scrolls away sideways.
class _TimeRuler extends StatelessWidget {
  const _TimeRuler({
    required this.controller,
    required this.pxPerMinute,
    required this.dayCount,
    required this.rangeStart,
    required this.torne,
  });

  final ScrollController controller;

  /// The grid's density (pixels per broadcast minute) at
  /// the current zoom.
  final double pxPerMinute;

  /// How many days the span holds.
  final int dayCount;

  /// The instant the span starts (the first day's JST
  /// midnight): each midnight's date is read from it.
  final DateTime rangeStart;

  /// Whether the torne-style guide paints: the ruler then
  /// carries the rainbow band — one pastel segment per
  /// hour, the hue wheel once around the clock
  /// (epg_torne_policy.dart) — under the same labels.
  final bool torne;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dateStyle = theme.textTheme.labelSmall?.copyWith(
      fontSize: 9,
      fontWeight: FontWeight.bold,
      color: torne ? epgRulerHourTextColor : theme.colorScheme.primary,
    );
    final hourStyle = torne
        ? theme.textTheme.bodySmall?.copyWith(
            color: epgRulerHourTextColor,
            fontWeight: FontWeight.w600,
          )
        : theme.textTheme.bodySmall;
    return SingleChildScrollView(
      controller: controller,
      physics: const NeverScrollableScrollPhysics(),
      child: SizedBox(
        height: dayCount * epgDayMinutes * pxPerMinute,
        child: Stack(
          children: [
            // The rainbow band (torne style): an hour-tall
            // segment per hour of every day, painted under
            // the labels. The labels, the midnights and the
            // scroll link are the classic ruler's, untouched.
            if (torne)
              for (var day = 0; day < dayCount; day++)
                for (var hour = 0; hour < 24; hour++)
                  Positioned(
                    top: (day * epgDayMinutes + hour * 60) * pxPerMinute,
                    left: 0,
                    right: 0,
                    height: 60 * pxPerMinute,
                    child: ColoredBox(color: epgRulerHourColor(hour)),
                  ),
            for (var day = 0; day < dayCount; day++) ...[
              // The day's date at its midnight, over the
              // hour 0 label that follows it.
              Positioned(
                top: day * epgDayMinutes * pxPerMinute + 1,
                left: 0,
                right: 0,
                child: Text(
                  _midnightLabel(day),
                  textAlign: TextAlign.center,
                  style: dateStyle,
                ),
              ),
              for (var hour = 0; hour < 24; hour++)
                Positioned(
                  top:
                      (day * epgDayMinutes + hour * 60) * pxPerMinute +
                      (hour == 0 ? 11 : 2),
                  left: 0,
                  right: 0,
                  child: Text(
                    '$hour',
                    textAlign: TextAlign.center,
                    style: hourStyle,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// `11/30` for the midnight that opens day [day] of
  /// the span, on the JST wall clock.
  String _midnightLabel(int day) {
    final wall = jstWallClock(rangeStart.add(Duration(days: day)));
    return '${wall.month}/${wall.day}';
  }
}

/// The continuous grid itself (owner request
/// 2026-11-29): one span of time holding every day,
/// scrolled by [controller]. Eight days across every
/// channel is far more tiles than any viewport shows,
/// so the grid builds only the window around the
/// scroll offset (see epg_continuous_policy.dart) —
/// the visible minutes widened by a screenful on both
/// sides, re-read as the scroll moves. The window is
/// quantized to half-hour steps: a scroll rebuilds the
/// tiles only when it has carried the window that far,
/// not on every pixel.
class _ContinuousGrid extends StatefulWidget {
  const _ContinuousGrid({
    required this.reg,
    required this.torne,
    required this.reservedIndex,
    required this.services,
    required this.hiddenGenres,
    required this.onWatchEvent,
    required this.onDeleteReserved,
    required this.onRecordEvent,
    required this.rangeStart,
    required this.totalMinutes,
    required this.controller,
    required this.pxPerMinute,
    required this.columnWidth,
    required this.viewportPx,
  });

  final RegisteredNasne reg;

  /// Whether the torne-style guide paints (pastel tiles —
  /// epg_torne_policy.dart), threaded to every tile.
  final bool torne;
  final EpgReservedIndex reservedIndex;
  final List<EpgServiceGuide> services;
  final Set<int> hiddenGenres;
  final void Function(Channel channel) onWatchEvent;

  /// Deletes the reservation covering a guide event
  /// (plan 124); wired by the screen to the device.
  final Future<void> Function(RecordSchedule schedule) onDeleteReserved;

  /// Records a guide event from its tile's menu (owner
  /// request 2026-11-27); wired by the screen to the
  /// repeat-choice record flow.
  final void Function(Channel channel, String channelName, EpgEvent event)
  onRecordEvent;

  /// The instant the span starts (the first day's JST
  /// midnight): every tile's place is measured from it.
  final DateTime rangeStart;

  /// The span's length in minutes (days × 1440).
  final int totalMinutes;
  final ScrollController controller;

  /// The grid's density (pixels per broadcast minute) at
  /// the current zoom.
  final double pxPerMinute;

  /// The width of one channel column at this layout
  /// (epg_layout_policy.dart).
  final double columnWidth;

  /// The grid viewport's height: the cull window's
  /// measure of one screenful.
  final double viewportPx;

  @override
  State<_ContinuousGrid> createState() => _ContinuousGridState();
}

class _ContinuousGridState extends State<_ContinuousGrid> {
  /// The window (in span minutes) the built tiles
  /// cover; see the widget's note.
  double _windowStart = 0;
  double _windowEnd = 0;

  /// How far (in span minutes) the window's start may
  /// lag the scroll before the tiles rebuild.
  static const double _windowStepMinutes = 30;

  @override
  void initState() {
    super.initState();
    _windowStart = 0;
    _windowEnd = widget.totalMinutes.toDouble();
    _readWindow();
    widget.controller.addListener(_onScrolled);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScrolled);
    super.dispose();
  }

  @override
  void didUpdateWidget(_ContinuousGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new density or viewport re-reads the window at
    // once: the tiles below are laid out from it in
    // this same build.
    if (oldWidget.pxPerMinute != widget.pxPerMinute ||
        oldWidget.viewportPx != widget.viewportPx ||
        oldWidget.totalMinutes != widget.totalMinutes) {
      _readWindow();
    }
  }

  /// The cull window for the scroll's current place:
  /// the visible minutes widened by a screenful on
  /// both sides (epg_continuous_policy.dart).
  void _readWindow() {
    final offset = widget.controller.hasClients
        ? widget.controller.offset
        : 0.0;
    final window = epgCullWindow(
      scrollOffsetPx: offset,
      viewportPx: widget.viewportPx,
      pxPerMinute: widget.pxPerMinute,
      bufferMinutes: widget.pxPerMinute > 0
          ? widget.viewportPx / widget.pxPerMinute
          : 0,
      totalMinutes: widget.totalMinutes,
    );
    _windowStart = window.startMinute;
    _windowEnd = window.endMinute;
  }

  void _onScrolled() {
    if (!widget.controller.hasClients) return;
    final offset = widget.controller.offset;
    final visibleStart = widget.pxPerMinute > 0
        ? offset / widget.pxPerMinute
        : 0.0;
    final visibleEnd = widget.pxPerMinute > 0
        ? (offset + widget.viewportPx) / widget.pxPerMinute
        : widget.totalMinutes.toDouble();
    // The built window still covers the viewport with
    // room to spare: nothing to rebuild yet.
    if (visibleStart >= _windowStart + _windowStepMinutes &&
        visibleEnd <= _windowEnd - _windowStepMinutes) {
      return;
    }
    if (visibleStart < _windowStart || visibleEnd > _windowEnd) {
      setState(_readWindow);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pxPerMinute = widget.pxPerMinute;
    final totalHeight = widget.totalMinutes * pxPerMinute;
    final now = DateTime.now();
    final nowMinute = now.difference(widget.rangeStart).inMinutes;
    final nowOffset = nowMinute >= 0 && nowMinute <= widget.totalMinutes
        ? nowMinute * pxPerMinute
        : null;
    return SingleChildScrollView(
      controller: widget.controller,
      child: SizedBox(
        height: totalHeight,
        child: Stack(
          children: [
            // Hour gridlines across the whole span; the
            // midnights carry a stronger line, the day
            // boundary the scroll crosses.
            for (var hour = 0; hour * 60 <= widget.totalMinutes; hour++)
              Positioned(
                top: hour * 60 * pxPerMinute,
                left: 0,
                right: 0,
                child: hour > 0 && (hour * 60) % epgDayMinutes == 0
                    ? Container(height: 2, color: theme.colorScheme.outline)
                    : const Divider(height: 1),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < widget.services.length; i++)
                  SizedBox(
                    width: widget.columnWidth,
                    height: totalHeight,
                    child: Stack(children: _tilesForService(i)),
                  ),
              ],
            ),
            if (nowOffset != null)
              Positioned(
                top: nowOffset,
                left: 0,
                right: 0,
                child: Container(height: 2, color: Colors.red),
              ),
          ],
        ),
      ),
    );
  }

  /// The tiles of one channel column: the service's
  /// events whose span meets the built window (see
  /// epg_continuous_policy.dart). An event the window
  /// leaves out builds nothing at all — the span is
  /// eight days long, and most of it is always
  /// off-screen.
  List<Widget> _tilesForService(int i) {
    final service = widget.services[i];
    final tiles = <Widget>[];
    for (final event in service.events) {
      final span = epgEventSpanInRange(
        rangeStart: widget.rangeStart,
        totalMinutes: widget.totalMinutes,
        start: event.start,
        end: event.end,
      );
      if (!epgSpanIntersectsWindow(
        spanStart: span.startMinute,
        spanEnd: span.endMinute,
        windowStart: _windowStart,
        windowEnd: _windowEnd,
      )) {
        continue;
      }
      tiles.add(
        _EventTile(
          key: ValueKey(
            '${service.channel.serviceId}-${event.eventId}-${event.start}',
          ),
          torne: widget.torne,
          event: event,
          channel: service.channel,
          channelName: service.channel.serviceName,
          reg: widget.reg,
          rangeStart: widget.rangeStart,
          totalMinutes: widget.totalMinutes,
          suppressed: epgGenreSuppressed(
            event.genreLevel1,
            widget.hiddenGenres,
          ),
          reserved: widget.reservedIndex.isReserved(service.channel, event),
          reservedSchedule: widget.reservedIndex.scheduleFor(
            service.channel,
            event,
          ),
          onDeleteReserved: widget.onDeleteReserved,
          onRecord: () => widget.onRecordEvent(
            service.channel,
            service.channel.serviceName,
            event,
          ),
          onWatch: () => widget.onWatchEvent(service.channel),
          pxPerMinute: widget.pxPerMinute,
        ),
      );
    }
    return tiles;
  }
}

/// One event's tile in the day grid.
///
/// A right click (desktop) or a long press (touch) on the
/// tile opens the programme's menu — 番組情報を見る /
/// 視聴する / 録画, or 録画解除 for a programme that
/// already has a reservation (owner requests 2026-11-27
/// and 2026-11-28; the composition is epg_menu_policy's).
/// The arrangement is the search
/// results' row menu's (see _SearchHitRow in
/// epg_search_screen.dart): an observing pointer listener
/// over the tile — it never takes the event, so the
/// tile's tap and the grid's pan scroll keep every pointer
/// event they already handle — a right click answered at
/// once, and a touch hold timed from the same listener,
/// never a gesture recogniser, so the hold is not
/// competed for. One consequence of not competing: the
/// tile's tap still lands when the held finger lifts, so
/// a hold that opened the menu swallows the tap that
/// follows it — that tap would open the detail dialog
/// over the menu. A programme that has already ended
/// opens no menu (see the library note), so its hold
/// swallows nothing and the tap tail opens the detail,
/// as a plain tap does.
class _EventTile extends StatefulWidget {
  const _EventTile({
    super.key,
    required this.torne,
    required this.event,
    required this.channel,
    required this.channelName,
    required this.reg,
    required this.rangeStart,
    required this.totalMinutes,
    required this.suppressed,
    required this.reserved,
    required this.reservedSchedule,
    required this.onDeleteReserved,
    required this.onRecord,
    required this.onWatch,
    required this.pxPerMinute,
  });

  /// Whether the torne-style guide paints: the tile then
  /// takes its genre's pastel (epg_torne_policy.dart)
  /// instead of the classic blend. The frame — reserved
  /// red over on-air accent — is shared either way.
  final bool torne;

  final EpgEvent event;
  final Channel channel;
  final String channelName;
  final RegisteredNasne reg;

  /// The instant the grid's continuous span starts
  /// (the first day's JST midnight), and its length in
  /// minutes: the tile's place in the span is measured
  /// from them (epg_continuous_policy.dart), so a
  /// programme that crosses midnight is one tile
  /// crossing the boundary.
  final DateTime rangeStart;
  final int totalMinutes;

  /// The event's genre is one the viewer marked as not
  /// watched (plan 95): the tile paints as a blank of plain
  /// surface colour — no tint, no text — so it does not draw
  /// the eye. The slot and the tap (the detail dialog) stay.
  final bool suppressed;

  /// The event already has a recording reservation
  /// (plan 120): the tile is framed in red, over whatever
  /// tint (or suppression blank) it otherwise paints, so
  /// the reservation reads at a glance without hiding
  /// the genre.
  final bool reserved;

  /// The reservation covering this event, when there is
  /// one (plan 124): the detail dialog offers deleting it
  /// instead of a new reservation.
  final RecordSchedule? reservedSchedule;

  /// Deletes [reservedSchedule] on the device (plan 124).
  final Future<void> Function(RecordSchedule schedule) onDeleteReserved;

  /// Reserves this tile's programme from its menu: the
  /// screen's own record run (its feedback lives there).
  final VoidCallback onRecord;

  /// Opens live viewing for this tile's channel (plan 95);
  /// the detail dialog — and now the tile's menu — offer
  /// it only while the event is on air.
  final VoidCallback onWatch;

  /// The grid's density (pixels per broadcast minute) at
  /// the current zoom: the tile's place and height in the
  /// day come from it.
  final double pxPerMinute;

  @override
  State<_EventTile> createState() => _EventTileState();
}

class _EventTileState extends State<_EventTile> {
  Timer? _longPressTimer;
  int? _longPressPointer;
  Offset? _longPressStart;

  /// The last hold opened the menu: the tap the finger's
  /// lift still delivers is that hold's tail, not a tap
  /// on the tile, and is swallowed once. A fresh press
  /// clears a leftover — a menu dismissed from its
  /// barrier never delivers the tap, and the next press
  /// on the tile is a new gesture, not that hold's tail.
  bool _swallowNextTap = false;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    super.dispose();
  }

  /// A right click (a secondary mouse button press) on
  /// the tile opens the programme's menu at the press
  /// point. A touch press starts the hold the long press
  /// is timed from, the same pair of arrangements as the
  /// search results' listener.
  void _onTilePointerDown(PointerDownEvent event) {
    if ((event.buttons & kSecondaryMouseButton) != 0) {
      unawaited(_showEventMenu(event.position));
      return;
    }
    if ((event.buttons & kPrimaryButton) != 0) {
      _swallowNextTap = false;
      if (event.kind == PointerDeviceKind.touch) {
        _longPressPointer = event.pointer;
        _longPressStart = event.position;
        _longPressTimer?.cancel();
        _longPressTimer = Timer(kLongPressTimeout, _onTileLongPressFired);
      }
    }
  }

  /// The held touch reached the long-press timeout still
  /// down: open the menu where the press began.
  void _onTileLongPressFired() {
    _longPressTimer = null;
    final start = _longPressStart;
    _longPressPointer = null;
    _longPressStart = null;
    if (start != null && mounted) {
      unawaited(_showEventMenu(start));
    }
  }

  /// Ends a tracked hold without opening the menu: the
  /// finger lifted or the press was cancelled before the
  /// timeout.
  void _onTilePointerEnd(PointerEvent event) {
    if (event.pointer != _longPressPointer) return;
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _longPressPointer = null;
    _longPressStart = null;
  }

  /// A tracked press that wanders past the touch slop is
  /// a pan of the grid, not a hold: it stops being a long
  /// press.
  void _onTilePointerMove(PointerMoveEvent event) {
    if (event.pointer != _longPressPointer) return;
    final start = _longPressStart;
    if (start != null && (event.position - start).distance > kTouchSlop) {
      _onTilePointerEnd(event);
    }
  }

  /// The programme's menu at [position], the search
  /// menu's shape: showMenu over a zero-size rect at the
  /// press point, its items from epg_menu_policy (the
  /// official app's shape). A programme that has already
  /// ended has nothing to offer — the detail dialog offers
  /// it no reservation either — so no menu opens, and
  /// nothing is swallowed: a hold's tap tail goes on to
  /// open the detail, as a plain tap does. When the menu
  /// does open, the tap tail is swallowed first, so it
  /// cannot open the detail over the menu.
  Future<void> _showEventMenu(Offset position) async {
    final event = widget.event;
    final actions = epgMenuActions(
      start: event.start,
      end: event.end,
      now: DateTime.now(),
      reserved: widget.reservedSchedule != null,
    );
    if (actions.isEmpty) return;
    _swallowNextTap = true;
    final overlay = Overlay.of(context).context.findRenderObject()!;
    final chosen = await showMenu<EpgMenuAction>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 0, 0),
        Offset.zero & (overlay as RenderBox).size,
      ),
      items: [for (final action in actions) epgMenuItem(action)],
    );
    if (chosen == null || !mounted) return;
    switch (chosen) {
      case EpgMenuAction.detail:
        _openDetail();
      case EpgMenuAction.watch:
        widget.onWatch();
      case EpgMenuAction.record:
        widget.onRecord();
      case EpgMenuAction.unrecord:
        final schedule = widget.reservedSchedule;
        if (schedule != null) {
          await confirmAndDeleteGuideReservation(
            context,
            schedule: schedule,
            onDeleteReserved: widget.onDeleteReserved,
          );
        }
    }
  }

  /// The tile's background. A suppressed genre paints
  /// the plain surface in both styles — drawing the eye
  /// is what suppression is against. Otherwise the
  /// classic guide blends the genre colour over the
  /// surface (epg_genre.dart), deepened on air
  /// (epg_onair_policy.dart); the torne guide paints the
  /// genre's pastel instead (epg_torne_policy.dart),
  /// deepened on air by the saturated colour over the
  /// pastel. The fallback for a genre without a colour
  /// is shared.
  Color _tileColor(
    ThemeData theme, {
    required bool onAir,
    required bool suppressed,
  }) {
    if (suppressed) return theme.colorScheme.surface;
    final fallback = theme.colorScheme.surfaceContainerHighest;
    if (widget.torne) {
      return onAir
          ? epgTorneOnAirTileColor(
              genreLevel1: widget.event.genreLevel1,
              fallback: fallback,
              accent: theme.colorScheme.primary,
            )
          : epgTorneGenreTileColor(
              genreLevel1: widget.event.genreLevel1,
              fallback: fallback,
            );
    }
    return onAir
        ? epgOnAirTileColor(
            genreLevel1: widget.event.genreLevel1,
            surface: theme.colorScheme.surface,
            fallback: fallback,
            accent: theme.colorScheme.primary,
          )
        : epgGenreTileColor(
            genreLevel1: widget.event.genreLevel1,
            surface: theme.colorScheme.surface,
            fallback: fallback,
          );
  }

  void _handleTap() {
    if (_swallowNextTap) {
      _swallowNextTap = false;
      return;
    }
    _openDetail();
  }

  /// The tile's plain tap (and the menu's 番組情報を見る):
  /// the shared programme detail dialog.
  void _openDetail() {
    showEpgEventDetail(
      context,
      reg: widget.reg,
      channel: widget.channel,
      channelName: widget.channelName,
      event: widget.event,
      onWatch: widget.onWatch,
      reservedSchedule: widget.reservedSchedule,
      onDeleteReserved: widget.onDeleteReserved,
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final suppressed = widget.suppressed;
    final reserved = widget.reserved;
    final theme = Theme.of(context);
    final span = epgEventSpanInRange(
      rangeStart: widget.rangeStart,
      totalMinutes: widget.totalMinutes,
      start: event.start,
      end: event.end,
    );
    final startMin = span.startMinute;
    final endMin = span.endMinute;
    final top = startMin * widget.pxPerMinute;
    // The floor is the compact form's one line (10px
    // text at a 1.1 height): a tile shorter than its
    // line would clip the glyphs it still shows.
    final height = math.max(
      12,
      (endMin - startMin) * widget.pxPerMinute - 1,
    );
    // On air right now (epg_onair_policy): the tile's
    // genre tint deepens and — unless the reserved frame
    // owns the edge — an accent frame joins it, so the
    // programme on air reads at a glance. A suppressed
    // tile stays the plain blank it is: drawing the eye
    // is exactly what suppression is against.
    final onAir =
        !suppressed &&
        epgEventIsOnAir(start: event.start, end: event.end, now: DateTime.now());
    final title = event.title;
    final timeText = formatTimeJst(event.start);
    // (The tile's background is _tileColor's: the classic
    // genre blend, or the torne pastel where the reskin
    // paints.)
    final timeStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.bold,
    );
    // Title lines that fit under the time line: the time line is
    // about 16px at the labelSmall size and a title line about
    // 17px, with 2px of vertical padding at each edge.
    final maxTitleLines = ((height - 4 - 16) / 17).floor();
    return Positioned(
      top: top,
      left: 1,
      right: 1,
      height: height.toDouble(),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onTilePointerDown,
        onPointerMove: _onTilePointerMove,
        onPointerUp: _onTilePointerEnd,
        onPointerCancel: _onTilePointerEnd,
        child: Container(
          // The tile's frame (plan 120, on-air emphasis)
          // is a foreground decoration: it paints over the
          // tile's edge and leaves the genre tint inside
          // untouched. The reserved frame owns the edge
          // when both apply (epg_onair_policy).
          foregroundDecoration: epgTileFrame(
            reserved: reserved,
            onAir: onAir,
            onAirColor: theme.colorScheme.primary,
          ),
          child: Material(
            // Tiles are tinted by the event's genre (plan 86,
            // plan 85 item 10); events without a known genre
            // keep the neutral colour they have always had.
            // A suppressed genre (plan 95) paints the plain
            // surface instead, with no text below. A tile on
            // air paints the deepened on-air tint instead of
            // the resting one.
            color: _tileColor(theme, onAir: onAir, suppressed: suppressed),
            borderRadius: BorderRadius.circular(3),
            // Tiles too short for their text must not paint outside
            // their box: spilled glyphs used to bleed into the tile
            // below and get half-covered there (plan 22).
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              borderRadius: BorderRadius.circular(3),
              onTap: _handleTap,
              child: suppressed
                  ? const SizedBox.expand()
                  : maxTitleLines >= 1
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(timeText, style: timeStyle),
                          if (title != null)
                            Expanded(
                              child: Text(
                                title,
                                style: theme.textTheme.bodySmall,
                                overflow: TextOverflow.ellipsis,
                                maxLines: maxTitleLines.clamp(1, 4),
                              ),
                            ),
                        ],
                      ),
                    )
                  : Padding(
                      // Compact form for tiles too short for two lines:
                      // time and title share one small line.
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            timeText,
                            style: timeStyle?.copyWith(
                              fontSize: 10,
                              height: 1.1,
                            ),
                          ),
                          if (title != null) ...[
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                title,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 10,
                                  height: 1.1,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The repeat sheet behind a guide programme's 録画
/// (owner request 2026-11-29; see epg_repeat_policy.dart
/// for the choices and what they mean): the official
/// app's reservation sheet — 一回録画 / 毎日 / 月〜土 /
/// 月〜金 / 毎週 — as a modal sheet of plain rows. The
/// sheet says on its face that a repeat is registered
/// as an おまかせ録画 rule, so the confirmation that
/// follows is not the first the viewer hears of the
/// mechanism. Null when the sheet is dismissed.
Future<EpgRepeatChoice?> showEpgRepeatChoiceSheet(
  BuildContext context, {
  required EpgEvent event,
}) {
  return showModalBottomSheet<EpgRepeatChoice>(
    context: context,
    builder: (sheetContext) => SafeArea(
      // The sheet's height is capped by the screen: on a
      // short one (a phone in landscape) the rows scroll
      // rather than overflow.
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('録画の繰り返し'),
              subtitle: Text('繰り返しは「おまかせ録画」のルールとして登録されます'),
            ),
            const Divider(height: 1),
            for (final choice in EpgRepeatChoice.values)
              ListTile(
                title: Text(epgRepeatChoiceLabel(choice, start: event.start)),
                onTap: () => Navigator.of(sheetContext).pop(choice),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Records a guide programme from its menu — the guide
/// tile's and the search row's 録画 (owner request
/// 2026-11-29): the repeat sheet first, then the
/// chosen path.
///
/// 一回録画 is the shared guide-event create (see
/// recordGuideEvent), reported in that path's wording.
/// A repeat registers the auto record rule the choice
/// generates from the programme (see
/// epg_repeat_policy.dart) — a rule already registered
/// in substance is reported, never duplicated — and
/// runs one check, so the instances already in the
/// held guide are reserved now, not at the next app
/// start. The confirmation names the mechanism, as
/// the sheet did.
Future<void> recordGuideEventWithRepeatChoice(
  BuildContext context, {
  required WidgetRef ref,
  required RegisteredNasne reg,
  required Channel channel,
  required String channelName,
  required EpgEvent event,
}) async {
  final choice = await showEpgRepeatChoiceSheet(context, event: event);
  if (choice == null || !context.mounted) return;
  if (choice == EpgRepeatChoice.once) {
    final result = await recordGuideEvent(
      ref: ref,
      reg: reg,
      channel: channel,
      event: event,
    );
    if (context.mounted) {
      showSnack(context, liveRecordResultMessage(result));
    }
    return;
  }
  final notifier = ref.read(autoRecordRulesProvider.notifier);
  // The stored rules land asynchronously (see
  // AutoRecordRulesNotifier): the duplicate test and
  // the add both wait for them, so a rule the viewer
  // already keeps is neither missed nor overwritten.
  final rules = await notifier.rulesWhenLoaded();
  final rule = buildAutoRecordRuleForRepeat(
    id: DateTime.now().microsecondsSinceEpoch.toString(),
    event: event,
    channel: channel,
    channelName: channelName,
    choice: choice,
  );
  if (!context.mounted) return;
  if (rule == null) {
    showSnack(context, epgRepeatUntitledMessage);
    return;
  }
  if (hasEquivalentAutoRecordRule(rules, rule)) {
    showSnack(context, epgRepeatDuplicateMessage);
    return;
  }
  await notifier.add(rule);
  await ref.read(autoRecordCheckerProvider).run();
  if (context.mounted) {
    showSnack(context, epgRepeatRegisteredMessage(choice, event.start));
  }
}

/// Shows the programme detail dialog for a guide [event],
/// with the reservation action wired to the prefilled form
/// when the event has not ended yet. Shared by the guide
/// grid's tiles and the programme search results (plan 86),
/// so both paths offer exactly the same detail and the same
/// way into a reservation.
///
/// Reserve from the guide (plan 28): opens the create form
/// prefilled with this event, through the same XSRS create
/// path as a manual reservation. Events that have already
/// ended cannot be reserved.
///
/// Watch from the guide (plan 95): while the event is on air,
/// [onWatch] — wired by the caller to the channel's live
/// viewing — is offered next to the reservation. Before the
/// start and after the end there is nothing of this event to
/// watch (the live stream carries whatever is on air then),
/// so the action is not shown at all.
///
/// Delete from the guide (plan 124): when the event is
/// already reserved — [reservedSchedule] is the concrete
/// reservation the guide's marking matched (plan 120) —
/// the dialog offers deleting that reservation instead of
/// the reservation form, through [onDeleteReserved].
void showEpgEventDetail(
  BuildContext context, {
  required RegisteredNasne reg,
  required Channel channel,
  required String channelName,
  required EpgEvent event,
  VoidCallback? onWatch,
  RecordSchedule? reservedSchedule,
  Future<void> Function(RecordSchedule schedule)? onDeleteReserved,
}) {
  final now = DateTime.now();
  final watchable =
      onWatch != null && !event.start.isAfter(now) && event.end.isAfter(now);
  showDialog<void>(
    context: context,
    builder: (dialogContext) => EpgEventDetailDialog(
      event: event,
      channelName: channelName,
      onReserve: event.end.isAfter(now)
          ? () {
              Navigator.of(dialogContext).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ScheduleFormPage.fromEpg(
                    reg,
                    channel: channel,
                    event: event,
                  ),
                ),
              );
            }
          : null,
      onWatch: watchable
          ? () {
              Navigator.of(dialogContext).pop();
              onWatch();
            }
          : null,
      onDeleteReservation: reservedSchedule != null && onDeleteReserved != null
          ? () => _deleteReservedFromDetail(
              context,
              dialogContext,
              reservedSchedule,
              onDeleteReserved,
            )
          : null,
    ),
  );
}

/// One row of the programme menu (see epg_menu_policy.dart
/// for which actions a programme gets, and their order).
/// Shared by the guide tile's menu and the search row's
/// menu, so both offer the same items in the same words.
PopupMenuItem<EpgMenuAction> epgMenuItem(EpgMenuAction action) {
  final (icon, label) = switch (action) {
    EpgMenuAction.detail => (Icons.info_outline, '番組情報を見る'),
    EpgMenuAction.watch => (Icons.live_tv, '視聴する'),
    EpgMenuAction.record => (Icons.fiber_manual_record, '録画'),
    EpgMenuAction.unrecord => (Icons.remove_circle_outline, '録画解除'),
  };
  return PopupMenuItem<EpgMenuAction>(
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

/// The delete flow behind the detail dialog's
/// delete-reservation action (plan 124): confirm, delete
/// the matched reservation on the device, then close the
/// detail and report. The reservation-list invalidation
/// rides along in [onDeleteReserved], so the guide's red
/// frame clears with the same repaint as the schedules
/// tab. A refusal from the device keeps the detail open
/// and shows the reason, the way the schedules tab's
/// delete does.
Future<void> _deleteReservedFromDetail(
  BuildContext context,
  BuildContext dialogContext,
  RecordSchedule schedule,
  Future<void> Function(RecordSchedule schedule) onDeleteReserved,
) async {
  final deleted = await _deleteReservedConfirmed(
    context,
    schedule,
    onDeleteReserved,
  );
  if (!deleted) return;
  if (context.mounted) {
    Navigator.of(dialogContext).pop();
    showSnack(context, '予約を削除しました');
  }
}

/// The confirmation and the device call behind deleting a
/// guide programme's reservation, shared by the detail
/// dialog's delete action and the programme menus'
/// 録画解除 (owner request 2026-11-28): one confirmation,
/// never two. True when the reservation was deleted. A
/// refusal from the device is reported here and answers
/// false, so the caller keeps whatever it has open; the
/// success report is the caller's, so it can first close
/// what it has open (the detail dialog).
Future<bool> _deleteReservedConfirmed(
  BuildContext context,
  RecordSchedule schedule,
  Future<void> Function(RecordSchedule schedule) onDeleteReserved,
) async {
  final ok = await confirmDialog(
    context,
    title: '予約を削除',
    message: '${formatDateTimeWithWeekdayJst(schedule.start)} の予約を削除しますか？',
  );
  if (!ok) return false;
  try {
    await onDeleteReserved(schedule);
  } on NasneError catch (e) {
    if (context.mounted) showSnack(context, userMessageForError(e));
    return false;
  }
  return true;
}

/// Deletes a guide programme's reservation from its menu
/// — the guide tile's and the search row's 録画解除: the
/// detail dialog's delete flow (see
/// [_deleteReservedConfirmed]) with no dialog to close:
/// confirm, delete, report.
Future<void> confirmAndDeleteGuideReservation(
  BuildContext context, {
  required RecordSchedule schedule,
  required Future<void> Function(RecordSchedule schedule) onDeleteReserved,
}) async {
  final deleted = await _deleteReservedConfirmed(
    context,
    schedule,
    onDeleteReserved,
  );
  if (deleted && context.mounted) showSnack(context, '予約を削除しました');
}

class EpgEventDetailDialog extends StatelessWidget {
  const EpgEventDetailDialog({
    super.key,
    required this.event,
    required this.channelName,
    this.onReserve,
    this.onWatch,
    this.onDeleteReservation,
  });

  final EpgEvent event;
  final String channelName;

  /// Opens the prefilled reservation form (plan 28); null when
  /// the event has already ended.
  final VoidCallback? onReserve;

  /// Opens the channel's live viewing (plan 95); null unless
  /// the event is on air now.
  final VoidCallback? onWatch;

  /// Deletes the reservation this event already has
  /// (plan 124); when given, it replaces the reservation
  /// action — a reserved event is un-reserved from here,
  /// not reserved twice.
  final VoidCallback? onDeleteReservation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final genreLabel = epgGenreLabel(event.genreLevel1);
    // TV: the primary action (reserve — or delete, which
    // replaces it for a reserved event (plan 124) — else
    // watch, else close) takes focus as the dialog opens
    // (plan 134). Exactly one action carries autofocus in
    // every combination; the destructive step itself is the
    // confirmation behind the delete action, which focuses
    // its cancel side (see confirmDialog).
    final tv = isTvVariant(context);
    return AlertDialog(
      title: Text(event.title ?? '番組情報なし'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(channelName, style: theme.textTheme.bodySmall),
            if (genreLabel != null)
              Text('ジャンル: $genreLabel', style: theme.textTheme.bodySmall),
            Text(
              '${formatDateTimeWithWeekdayJst(event.start)} 〜 '
              '${formatTimeJst(event.end)}'
              '（${event.duration.inMinutes}分）',
              style: theme.textTheme.bodyMedium,
            ),
            if (event.shortText != null && event.shortText!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(event.shortText!),
            ],
            if (event.description != null && event.description!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('番組内容', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(event.description!),
            ],
            if (event.cast != null && event.cast!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('出演者', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(event.cast!),
            ],
            for (final item in event.extendedItems) ...[
              const SizedBox(height: 12),
              Text(item.label, style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(item.value),
            ],
            if (event.extendedText != null &&
                event.extendedText!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(event.extendedText!),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          autofocus:
              tv &&
              onWatch == null &&
              onReserve == null &&
              onDeleteReservation == null,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('閉じる'),
        ),
        if (onWatch != null)
          FilledButton.icon(
            autofocus: tv && onReserve == null && onDeleteReservation == null,
            onPressed: onWatch,
            icon: const Icon(Icons.live_tv, size: 18),
            label: const Text('試聴'),
          ),
        if (onDeleteReservation != null)
          FilledButton.icon(
            autofocus: tv,
            onPressed: onDeleteReservation,
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('予約を削除'),
          )
        else if (onReserve != null)
          FilledButton.icon(
            autofocus: tv,
            onPressed: onReserve,
            icon: const Icon(Icons.fiber_manual_record, size: 18),
            label: const Text('録画予約'),
          ),
      ],
    );
  }
}
