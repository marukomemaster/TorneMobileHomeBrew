/// The TV edition's remote playback receiver (owner
/// request 2026-12-01): wrapped around the app shell, it
/// runs the cast server (app/remote_cast_server.dart)
/// for the app's lifetime and turns accepted commands
/// into the same playback starts a local tap runs —
/// playRecordedTitle for a recording, startLiveChannel
/// Viewing for a channel.
///
/// Limits, stated rather than hidden: nothing here can
/// wake a process the system has killed — the receiver
/// exists only while this app's process lives. Resident
/// mode (the settings toggle; app/resident_service.dart)
/// stretches that lifetime: a foreground service keeps
/// the process alive after the viewer leaves the app,
/// and a command that arrives in the background asks the
/// platform to bring the app forward, holding the launch
/// until the next resume when the platform refuses. A
/// cast start never asks the resume question — nobody
/// is at the TV to answer it, so a recording opens at
/// its recorded position, as an in-player switch does.
///
/// The stop command closes the player this receiver
/// opened: the play flow's future completes when its
/// route is popped, which is also how the receiver knows
/// the player is gone (however it was closed).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import '../app/remote_cast_providers.dart';
import '../app/remote_cast_server.dart';
import '../app/state.dart';
import '../core/core.dart';
import 'live_screen.dart';
import 'titles_screen.dart';

class RemoteCastReceiverHost extends ConsumerStatefulWidget {
  const RemoteCastReceiverHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<RemoteCastReceiverHost> createState() =>
      _RemoteCastReceiverHostState();
}

class _RemoteCastReceiverHostState
    extends ConsumerState<RemoteCastReceiverHost>
    with WidgetsBindingObserver {
  RemoteCastServer? _server;

  /// A player this receiver opened is on screen. Set when
  /// a cast start launches, cleared when the play flow's
  /// future completes — the flow returns when its player
  /// route is popped, by the viewer or by a stop command.
  bool _remotePlayerOpen = false;

  /// A launch held because its command arrived while the
  /// app was in the background and the bring-to-front
  /// request has not landed. Runs on the next resume; a
  /// newer play command replaces an older held one.
  Future<void> Function()? _pendingLaunch;

  /// Whether the app is in the foreground. Cast commands
  /// normally arrive while it is (v1's assumption); in
  /// resident mode they can also arrive while it is not.
  bool get _isResumed =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_start());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pendingLaunch = null;
    final server = _server;
    _server = null;
    if (server != null) unawaited(server.close());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final pending = _pendingLaunch;
    if (pending == null) return;
    _pendingLaunch = null;
    unawaited(pending());
  }

  void _log(String message) {
    ref.read(diagLogProvider)(DiagCategory.ui, message);
  }

  Future<void> _start() async {
    if (!mounted) return;
    if (!ref.read(remoteCastReceiverEnabledProvider)) return;
    final pairing = ref.read(remoteCastPairingProvider.notifier);
    final server = RemoteCastServer(
      // A pair attempt generates the PIN on first use, so
      // pairing works even before the settings screen —
      // the place the PIN is read from — is ever opened.
      currentPin: pairing.ensurePin,
      currentToken: pairing.currentToken,
      issueToken: pairing.issueToken,
      onCommand: _handleCommand,
      log: (message) => ref.read(diagLogProvider)(DiagCategory.ui, message),
    );
    try {
      await server.start();
      _server = server;
    } catch (e) {
      // A port conflict or a platform refusal leaves the
      // app fully usable; only the receiver is absent.
      _log('remote cast: server start failed ($e)');
      return;
    }
    // Resident mode: a stored ON choice starts the
    // foreground service again on each launch. The
    // service is not sticky, so a process death ends it;
    // this launch — in the foreground, as Android asks of
    // a foreground-service start — is where it resumes.
    if (ref.read(remoteCastResidentEnabledProvider)) {
      await ref.read(remoteCastResidentProvider.notifier).restoreService();
    }
  }

  Future<RemoteCastError?> _handleCommand(RemoteCastCommand command) async {
    switch (command.type) {
      case RemoteCastCommandType.stop:
        _stopRemotePlayer();
        return null;
      case RemoteCastCommandType.playTitle:
      case RemoteCastCommandType.playLive:
        return _handlePlay(command);
    }
  }

  Future<RemoteCastError?> _handlePlay(RemoteCastCommand command) async {
    final List<RegisteredNasne> registrations;
    try {
      registrations = await ref.read(registrationsProvider.future);
    } catch (_) {
      return RemoteCastError.serverError;
    }
    RegisteredNasne? reg;
    for (final r in registrations) {
      if (r.host == command.unitHost) {
        reg = r;
        break;
      }
    }
    // The phone named a unit this TV has not registered:
    // the two apps' registration lists are independent,
    // and this is the answer that keeps them honest.
    if (reg == null) return RemoteCastError.unitNotFound;

    if (command.type == RemoteCastCommandType.playTitle) {
      final title = await _resolveTitle(reg, command.titleId!);
      if (title == null) return RemoteCastError.titleNotFound;
      unawaited(_launch(reg: reg, title: title));
      return null;
    }
    final channel = await _resolveChannel(reg, command);
    if (channel == null) return RemoteCastError.channelNotFound;
    unawaited(_launch(reg: reg, channel: channel));
    return null;
  }

  /// Finds the title the command names: the loaded list
  /// when it is complete, a fresh fetch otherwise. A
  /// fetch failure propagates (the server answers it as
  /// a server error); only a genuine absence is a
  /// not-found.
  Future<RecordedTitle?> _resolveTitle(
    RegisteredNasne reg,
    String titleId,
  ) async {
    final loaded = ref.read(titlesProvider(reg)).value;
    if (loaded != null && loaded.complete) {
      for (final t in loaded.titles) {
        if (t.id == titleId) return t;
      }
      return null;
    }
    final service = ref.read(deviceServicesProvider(reg)).titles;
    await for (final stage in service.listTitlesProgressively()) {
      if (!stage.complete) continue;
      for (final t in stage.titles) {
        if (t.id == titleId) return t;
      }
      return null;
    }
    return null;
  }

  /// Finds the channel the command's broadcast triple
  /// names, in a fresh live list.
  Future<LiveChannel?> _resolveChannel(
    RegisteredNasne reg,
    RemoteCastCommand command,
  ) async {
    final bands = await ref
        .read(deviceServicesProvider(reg))
        .live
        .listLiveChannels();
    for (final band in bands) {
      for (final channel in band.channels) {
        if (channel.networkId == command.networkId &&
            channel.transportStreamId == command.transportStreamId &&
            channel.serviceId == command.serviceId) {
          return channel;
        }
      }
    }
    return null;
  }

  /// Starts a cast playback, bringing the app forward
  /// first when the command arrived in the background
  /// (resident mode). The playback itself is [_launchNow];
  /// this wrapper only decides when it may run.
  Future<void> _launch({
    required RegisteredNasne reg,
    RecordedTitle? title,
    LiveChannel? channel,
  }) async {
    if (!mounted) return;
    if (_isResumed) {
      await _launchNow(reg: reg, title: title, channel: channel);
      return;
    }
    // The command arrived while the app was in the
    // background: hold the launch, ask the platform to
    // bring the app forward, and give the request a
    // moment to land. Whether it lands is the system's
    // to say — background activity starts are restricted
    // on Android 10+ — so a refused request leaves the
    // launch held for the next resume (the lifecycle
    // observer above takes it) instead of lost.
    _pendingLaunch = () => _launchNow(reg: reg, title: title, channel: channel);
    await _bringToFront();
    for (var i = 0; i < 20 && mounted && !_isResumed; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (mounted && !_isResumed) {
      _log('remote cast: still in background; launch held for next resume');
    }
  }

  /// Asks the platform to bring the app to the front.
  /// The outcome is logged either way; the lifecycle, not
  /// this answer, decides whether the held launch runs.
  Future<void> _bringToFront() async {
    try {
      final dispatched = await ref
          .read(residentServiceGuardProvider)
          .bringToFront();
      _log('remote cast: bring to front answered $dispatched');
    } catch (e) {
      _log('remote cast: bring to front failed ($e)');
    }
  }

  /// Shows the receipt notice, then starts the playback
  /// through the shared flows at the saved quality.
  Future<void> _launchNow({
    required RegisteredNasne reg,
    RecordedTitle? title,
    LiveChannel? channel,
  }) async {
    if (!mounted) return;
    await _showNotice(title?.title ?? channel?.programTitle ?? '');
    if (!mounted) return;
    final useMobile = ref.read(playbackQualityProvider);
    _remotePlayerOpen = true;
    final Future<void> playing = title != null
        ? playRecordedTitle(
            context: context,
            ref: ref,
            reg: reg,
            title: title,
            useMobile: useMobile,
            askResume: false,
          )
        : startLiveChannelViewing(
            context: context,
            ref: ref,
            reg: reg,
            channel: channel!,
            useMobile: useMobile,
          );
    unawaited(
      playing.whenComplete(() {
        _remotePlayerOpen = false;
      }),
    );
  }

  /// The receipt notice: a dialog naming what was asked
  /// for, dismissed by a timer — it is a heads-up, not a
  /// question, so it carries no actions. Playback starts
  /// once it closes.
  Future<void> _showNotice(String contentName) async {
    var dismissed = false;
    final shown = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('スマホから再生リクエスト'),
        content: Text(contentName),
      ),
    );
    unawaited(
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (!dismissed && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      }),
    );
    await shown;
    dismissed = true;
  }

  /// Closes the player this receiver opened. The play
  /// flow's completion clears [_remotePlayerOpen]; a stop
  /// with no remote player open is a no-op the phone
  /// still hears as accepted.
  void _stopRemotePlayer() {
    if (!_remotePlayerOpen || !mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
