/// The panel under the picture in the portrait live
/// layout (owner request 2026-12-03; see
/// player_portrait_policy.dart for the layout's scope):
/// the channel's logo, number and name, the buffer and
/// LIVE chips, the programme now on air with its
/// progress and the one that follows, a volume slider,
/// a grid of large pill buttons wired to the player's
/// existing actions, and the programme's detail text.
///
/// The panel is a separate widget for the same reason
/// the standing channel panel is (see
/// [PlayerChannelPanel]): the real player screen cannot
/// be pumped in a widget test (media_kit's Player needs
/// libmpv), so the panel takes plain values, streams and
/// callbacks and is pumped on its own. Everything it
/// offers already exists in the player — the panel adds
/// no playback feature of its own:
///
/// - 一時停止 / 再生: the player's play-or-pause.
/// - 字幕: the player's caption toggle, which the
///   subtitle settings steer exactly as they steer the
///   app bar's caption button.
/// - 音声: the player's audio track switch, offered
///   while the stream carries two or more tracks.
/// - バッファ: the standing playback buffer choice,
///   cycled through its values; like the settings
///   screen's choice, it applies from the next playback.
/// - 録画 / 録画停止 / 予約を取り消し: the player's
///   state-aware programme action, under the same label
///   and icon the control bars use.
/// - 全画面: the video's own fullscreen, entered
///   through the video state the screen hands over.
/// - PinP: the platform's picture-in-picture, entered
///   through the PiP bridge (app/picture_in_picture.dart);
///   the button stands only where the platform reported
///   support, and while the window floats the player
///   screen shows the picture alone, so the panel is
///   not there to be pressed again.
/// - TVで再生: remote playback — the channel being
///   watched, sent to the paired TV over the standing
///   cast path (the channel detail's own button, see
///   remote_cast_screen.dart). The button stands only
///   where the detail screens' button stands: the
///   sender runs, a TV is registered, and the channel
///   carries the broadcast triple the command names
///   it by. The panel makes no cast decision of its
///   own; the screen hands the offer and the press
///   over, and the shared send reports the outcome.
///
/// Buttons for features the app does not have — an
/// in-player quality switch, a recording timeshift
/// toggle — are not placed (see the policy's library
/// comment). The bar under the programme title is a
/// progress display, not a seek control: a live stream
/// here is unseekable by design.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/bs_epg_providers.dart';
import '../app/cs_epg_providers.dart';
import '../app/providers.dart';
import '../app/state.dart';
import '../core/core.dart';
import 'format.dart';
import 'player_portrait_policy.dart';
import 'player_record_policy.dart';
import 'player_track_policy.dart';
import 'player_volume_policy.dart';
import 'torne_style_policy.dart';

class PlayerPortraitPanel extends ConsumerStatefulWidget {
  const PlayerPortraitPanel({
    super.key,
    required this.reg,
    required this.channelName,
    required this.broadcastingType,
    required this.serviceId,
    required this.channelNumber,
    required this.programme,
    required this.playingStream,
    required this.initialPlaying,
    required this.bufferStream,
    required this.initialBuffer,
    required this.volumeStream,
    required this.initialVolume,
    required this.onTogglePlayPause,
    required this.onVolumeChanged,
    required this.subtitlesOn,
    required this.subtitlesEnabled,
    required this.onToggleSubtitles,
    required this.audioTrackCount,
    required this.selectedAudioIndex,
    required this.onSelectAudio,
    required this.onFullscreen,
    this.pipSupported = false,
    this.onEnterPictureInPicture,
    this.castOffered = false,
    this.onCastToTv,
    required this.recordOffered,
    required this.recordState,
    required this.onRecordAction,
  });

  /// The unit the viewing belongs to; null keeps the
  /// header without a logo (the number can still come
  /// from the programme's guide channel).
  final RegisteredNasne? reg;

  /// The channel being watched, as the player's heading
  /// names it.
  final String channelName;

  /// The watched channel's broadcast identity, from its
  /// zap target where the viewing carries one: what the
  /// logo resolution matches on. The programme's guide
  /// channel identity is the fallback (see
  /// [PlayerLiveProgramme]).
  final int? broadcastingType;
  final int? serviceId;
  final int? channelNumber;

  /// The programme now on air, as last resolved; null
  /// while none has landed (or none could be resolved):
  /// the programme block and the detail section then
  /// stay away, and the buttons still stand.
  final PlayerLiveProgramme? programme;

  /// The player's playing state, live: the play / pause
  /// button follows it.
  final Stream<bool> playingStream;
  final bool initialPlaying;

  /// The player's buffered-ahead amount, live: the
  /// buffer chip follows it.
  final Stream<Duration> bufferStream;
  final Duration initialBuffer;

  /// The player's volume, live, in mpv's percent units
  /// (see player_volume_policy for the range).
  final Stream<double> volumeStream;
  final double initialVolume;

  /// Play / pause, the player's own.
  final VoidCallback onTogglePlayPause;

  /// Sets the playback volume to an absolute level, the
  /// built-in controls' semantics.
  final ValueChanged<double> onVolumeChanged;

  /// The caption toggle's standing state and whether
  /// the stream carries captions to toggle at all.
  final bool subtitlesOn;
  final bool subtitlesEnabled;
  final VoidCallback onToggleSubtitles;

  /// The audio switch: how many real audio tracks the
  /// stream carries and which one is selected.
  final int audioTrackCount;
  final int selectedAudioIndex;
  final ValueChanged<int> onSelectAudio;

  /// Enters the video's fullscreen.
  final VoidCallback onFullscreen;

  /// Picture-in-picture: whether the platform reported
  /// support (asked once by the player screen at open)
  /// and the entry request itself. The PinP button
  /// stands only when both are in hand; the default —
  /// an unsupported platform, a screen that never
  /// asked — keeps the grid the shape it had before
  /// PiP existed.
  final bool pipSupported;
  final VoidCallback? onEnterPictureInPicture;

  /// Remote playback: whether the viewing offers the
  /// watched channel to the paired TV at all, and the
  /// press itself. The button stands only when both are
  /// in hand — the detail screens' standing terms (the
  /// sender runs, a TV is registered, the channel
  /// carries its broadcast triple), judged by the player
  /// screen, so an unregistered TV leaves no button
  /// rather than a dead one, exactly as the detail
  /// screens leave none. The default — a screen that
  /// never offers — keeps the grid the shape it had
  /// before the button existed.
  final bool castOffered;
  final VoidCallback? onCastToTv;

  /// The record action: whether the viewing offers it
  /// at all, the watched programme's reservation state
  /// (its label and icon), and the press itself — null
  /// while a record, stop, channel switch or open is in
  /// flight, so the button holds off without moving.
  final bool recordOffered;
  final LiveProgrammeReservationState recordState;
  final VoidCallback? onRecordAction;

  @override
  ConsumerState<PlayerPortraitPanel> createState() =>
      _PlayerPortraitPanelState();
}

class _PlayerPortraitPanelState extends ConsumerState<PlayerPortraitPanel> {
  /// The clock the progress block reads: refreshed on a
  /// timer, so the bar and the remaining time follow the
  /// broadcast while the viewer simply watches.
  late DateTime _now;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _ticker = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  /// The watched channel's logo bytes, resolved from
  /// the unit's logo map of its band, the channel
  /// panel's way: matched on the service id, from the
  /// zap target's identity or the programme's guide
  /// channel. Null when there is no unit, no identity,
  /// or no logo for the channel.
  List<int>? _logoBytes(WidgetRef ref) {
    final reg = widget.reg;
    final type = widget.broadcastingType ?? widget.programme?.broadcastingType;
    final serviceId = widget.serviceId ?? widget.programme?.serviceId;
    if (reg == null || type == null || serviceId == null) return null;
    final logos = switch (type) {
      terrestrialBroadcastingType =>
        ref.watch(channelLogosProvider(reg)).value,
      bsBroadcastingType => ref.watch(bsChannelLogosProvider(reg)).value,
      csBroadcastingType => ref.watch(csChannelLogosProvider(reg)).value,
      _ => null,
    };
    return logos?[serviceId];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final programme = widget.programme;
    final number = widget.channelNumber ?? programme?.channelNumber;
    final logoBytes = _logoBytes(ref);
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildChannelHeader(theme, logoBytes, number),
            const SizedBox(height: 10),
            _buildChips(theme),
            const SizedBox(height: 12),
            if (programme != null)
              _buildProgrammeBlock(theme, programme)
            else
              Text(
                '番組情報なし',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 8),
            _buildVolumeRow(theme),
            const SizedBox(height: 4),
            _buildButtonGrid(theme),
            if (programme != null) _buildDetail(theme, programme),
          ],
        ),
      ),
    );
  }

  /// Logo, number chip and channel name — the reference
  /// layout's identity row, from the same resolution the
  /// channel panel and the live list use.
  Widget _buildChannelHeader(
    ThemeData theme,
    List<int>? logoBytes,
    int? number,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 64,
          height: 30,
          child: logoBytes == null
              ? null
              : Image.memory(
                  Uint8List.fromList(logoBytes),
                  fit: BoxFit.contain,
                  alignment: Alignment.centerLeft,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
        ),
        if (number != null) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              border: Border.all(color: theme.colorScheme.outline),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              torneChannelNumberText(number),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            widget.channelName,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  /// The buffer chip (the player's own buffered amount,
  /// live) and the LIVE chip beside it.
  Widget _buildChips(ThemeData theme) {
    return Row(
      children: [
        StreamBuilder<Duration>(
          stream: widget.bufferStream,
          initialData: widget.initialBuffer,
          builder: (context, snapshot) => _chip(
            theme,
            liveBufferChipLabel(snapshot.data ?? Duration.zero),
            filled: false,
          ),
        ),
        const SizedBox(width: 8),
        _chip(theme, 'LIVE', filled: true),
      ],
    );
  }

  Widget _chip(ThemeData theme, String label, {required bool filled}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: filled
            ? theme.colorScheme.error
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: filled
              ? theme.colorScheme.onError
              : theme.colorScheme.onSurface,
        ),
      ),
    );
  }

  /// Title, span and remaining, the progress display,
  /// and the following programme's line.
  Widget _buildProgrammeBlock(ThemeData theme, PlayerLiveProgramme programme) {
    final elapsed = _now.difference(programme.start);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          programme.title ?? '番組情報なし',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          '${formatTimeJst(programme.start)}–${formatTimeJst(programme.end)}'
          '（${liveProgrammeRemainingLabel(end: programme.end, now: _now)}）',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: liveProgrammeProgress(
              start: programme.start,
              end: programme.end,
              now: _now,
            ),
            minHeight: 4,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
            color: theme.colorScheme.error,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                '経過 ${formatDurationSeconds(elapsed.isNegative ? 0 : elapsed.inSeconds)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Text(
              '● 現在位置 (LIVE)',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
        if (programme.hasNext) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text('次', style: theme.textTheme.bodySmall),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${formatTimeJst(programme.nextStart!)}–'
                  '${formatTimeJst(programme.nextEnd!)} '
                  '${programme.nextTitle ?? ''}',
                  style: theme.textTheme.bodyMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// The volume slider: the player's volume, set
  /// absolutely — the built-in controls' semantics (see
  /// player_volume_policy).
  Widget _buildVolumeRow(ThemeData theme) {
    return Row(
      children: [
        Icon(
          Icons.volume_up,
          size: 22,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        Expanded(
          child: StreamBuilder<double>(
            stream: widget.volumeStream,
            initialData: widget.initialVolume,
            builder: (context, snapshot) => Slider(
              value: (snapshot.data ?? widget.initialVolume).clamp(
                0.0,
                maxPlaybackVolume,
              ),
              min: 0,
              max: maxPlaybackVolume,
              onChanged: widget.onVolumeChanged,
            ),
          ),
        ),
      ],
    );
  }

  /// The pill grid: two to a row, in the reference
  /// layout's order — transport and fullscreen, captions
  /// and audio, buffer and the programme action, and a
  /// last row the cast and PinP buttons share, each
  /// standing only where its own offer lets it.
  Widget _buildButtonGrid(ThemeData theme) {
    final bufferSeconds = ref.watch(playbackBufferProvider);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: StreamBuilder<bool>(
                stream: widget.playingStream,
                initialData: widget.initialPlaying,
                builder: (context, snapshot) {
                  final playing = snapshot.data ?? widget.initialPlaying;
                  return _pill(
                    icon: playing ? Icons.pause : Icons.play_arrow,
                    label: playing ? '一時停止' : '再生',
                    onPressed: widget.onTogglePlayPause,
                  );
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _pill(
                icon: Icons.fullscreen,
                label: '全画面',
                onPressed: widget.onFullscreen,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _pill(
                icon: widget.subtitlesOn
                    ? Icons.closed_caption
                    : Icons.closed_caption_off,
                label: widget.subtitlesOn ? '字幕 ON' : '字幕 OFF',
                onPressed: widget.subtitlesEnabled
                    ? widget.onToggleSubtitles
                    : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _pill(
                icon: Icons.audiotrack,
                label: '音声: ${audioTrackLabel(widget.selectedAudioIndex)}',
                onPressed: canSwitchAudio(widget.audioTrackCount)
                    ? () => widget.onSelectAudio(
                        (widget.selectedAudioIndex + 1) %
                            widget.audioTrackCount,
                      )
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _pill(
                icon: Icons.hourglass_empty,
                label: liveBufferButtonLabel(bufferSeconds),
                onPressed: () => ref
                    .read(playbackBufferProvider.notifier)
                    .set(nextLiveBufferSeconds(bufferSeconds)),
              ),
            ),
            if (widget.recordOffered) ...[
              const SizedBox(width: 10),
              Expanded(
                child: _pill(
                  icon: liveProgrammeActionIcon(widget.recordState),
                  label: liveProgrammeActionLabel(widget.recordState),
                  onPressed: widget.onRecordAction,
                ),
              ),
            ],
          ],
        ),
        if (_castStands || _pipStands) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              if (_castStands)
                Expanded(
                  child: _pill(
                    icon: Icons.tv_outlined,
                    label: 'TVで再生',
                    onPressed: widget.onCastToTv,
                  ),
                ),
              if (_castStands && _pipStands) const SizedBox(width: 10),
              if (_pipStands)
                Expanded(
                  child: _pill(
                    icon: Icons.picture_in_picture_alt,
                    label: 'PinP',
                    onPressed: widget.onEnterPictureInPicture,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// Whether the cast button stands: the offer and the
  /// press both in hand (see [castOffered]).
  bool get _castStands => widget.castOffered && widget.onCastToTv != null;

  /// Whether the PinP button stands: the platform's
  /// support and the entry both in hand (see
  /// [pipSupported]).
  bool get _pipStands =>
      widget.pipSupported && widget.onEnterPictureInPicture != null;

  Widget _pill({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        // A size under the button default, so the longer
        // labels (the buffer choice's) fit a half-width
        // pill whole on a phone.
        textStyle: Theme.of(context).textTheme.bodyMedium,
      ),
    );
  }

  /// The programme's detail text, composed the way the
  /// guide's detail dialog composes it: the meta line,
  /// the summary, then the labelled extended items.
  Widget _buildDetail(ThemeData theme, PlayerLiveProgramme programme) {
    final headerStyle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w700,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 32),
        Text('番組詳細', style: headerStyle),
        const SizedBox(height: 6),
        Text(
          '${widget.channelName} ・ '
          '${formatDateTimeWithWeekdayJst(programme.start)} 〜 '
          '${formatTimeJst(programme.end)}'
          '${programme.genreLabel != null ? ' ・ ${programme.genreLabel}' : ''}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (programme.shortText != null &&
            programme.shortText!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(programme.shortText!),
        ],
        if (programme.description != null &&
            programme.description!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('番組内容', style: headerStyle),
          const SizedBox(height: 4),
          Text(programme.description!),
        ],
        if (programme.cast != null && programme.cast!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('出演者', style: headerStyle),
          const SizedBox(height: 4),
          Text(programme.cast!),
        ],
        for (final item in programme.extendedItems) ...[
          const SizedBox(height: 12),
          Text(item.label, style: headerStyle),
          const SizedBox(height: 4),
          Text(item.value),
        ],
        if (programme.extendedText != null &&
            programme.extendedText!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(programme.extendedText!),
        ],
      ],
    );
  }
}
