/// The subtitle display settings screen (owner
/// request, 2026-12-02): the stored default for the
/// player's caption toggle, and the caption style —
/// text size, outline / shadow, background box — the
/// player pins before open as mpv `sub-*` properties.
/// The choices and the property mapping live in
/// player_subtitle_policy.dart; this screen only
/// presents them, following the caption settings
/// screen of another app the owner uses.
///
/// The preview at the top is drawn by this screen's own
/// widgets from the current choices. It is an
/// approximation for choosing a style, NOT the app's
/// caption rendering: real captions are rendered by the
/// bundled libmpv (libaribb24 → ASS), whose styles may
/// override the outline and background chosen here —
/// the screen's closing note says so to the viewer, and
/// the policy file carries the full reasoning. The
/// effect on a real device is unverified.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import 'player_subtitle_policy.dart';

/// The settings list's one-line summary of the current
/// subtitle choices (the entry tile's subtitle).
String subtitleSettingsSummary(SubtitleSettings settings) =>
    '既定：${settings.defaultOn ? 'オン' : 'オフ'} / 文字サイズ：${settings.textSize.label}';

class SubtitleSettingsScreen extends ConsumerWidget {
  const SubtitleSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(subtitleSettingsProvider);
    final notifier = ref.read(subtitleSettingsProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        title: const Text('字幕表示設定'),
        actions: [
          TextButton(
            onPressed: () => notifier.reset(),
            child: const Text('初期設定に戻す'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          _SubtitleStylePreview(settings: settings),
          const SizedBox(height: 16),
          Text(
            '字幕表示（再生時の既定）',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('再生開始時に字幕を表示する'),
            value: settings.defaultOn,
            onChanged: (value) => notifier.setDefaultOn(value),
          ),
          Text(
            '再生を始めるときの字幕の初期状態です。'
            '再生中に切り替えた状態はその再生の間だけのもので、'
            'この設定は変わりません。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 24),
          Text('文字サイズ', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<SubtitleTextSize>(
            segments: [
              for (final size in SubtitleTextSize.values)
                ButtonSegment(value: size, label: Text(size.label)),
            ],
            selected: {settings.textSize},
            onSelectionChanged: (selection) =>
                notifier.setTextSize(selection.first),
          ),
          const SizedBox(height: 24),
          Text('文字の縁取り・影', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final outline in SubtitleOutline.values)
                ChoiceChip(
                  label: Text(outline.label),
                  selected: settings.outline == outline,
                  onSelected: (_) => notifier.setOutline(outline),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text('背景色', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<SubtitleBackgroundColor>(
            segments: [
              for (final color in SubtitleBackgroundColor.values)
                ButtonSegment(value: color, label: Text(color.label)),
            ],
            selected: {settings.backgroundColor},
            onSelectionChanged: (selection) =>
                notifier.setBackgroundColor(selection.first),
          ),
          const SizedBox(height: 24),
          Text('背景の透明度', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final opacity in SubtitleBackgroundOpacity.values)
                ChoiceChip(
                  label: Text(opacity.label),
                  selected: settings.backgroundOpacity == opacity,
                  onSelected: (_) => notifier.setBackgroundOpacity(opacity),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            '※ 字幕の表示位置や話者ごとの文字色などは、番組側の情報に合わせて'
            '自動で反映されます。縁取りや背景は、字幕データ側の指定が優先されて、'
            'ここで選んだとおりにならない場合があります。'
            '設定は次の再生から反映されます。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// The style preview at the top of the screen: sample
/// caption lines over a stand-in picture, drawn with the
/// current choices. A static approximation (see the
/// library comment), not the player's rendering.
class _SubtitleStylePreview extends StatelessWidget {
  const _SubtitleStylePreview({required this.settings});

  final SubtitleSettings settings;

  /// The preview's font size for each text size choice:
  /// the box stands in for a 16:9 picture at phone
  /// width, so the sizes are chosen to read at that
  /// scale, in the same proportions as the mpv scale
  /// steps (0.8 / 1 / 1.3).
  double get _fontSize => switch (settings.textSize) {
    SubtitleTextSize.small => 13,
    SubtitleTextSize.medium => 16,
    SubtitleTextSize.large => 20,
  };

  /// The outline's stroke width at preview scale, as a
  /// fraction of the font size; the shadow treatment
  /// keeps a hairline outline under its shadow.
  double get _strokeWidth => switch (settings.outline) {
    SubtitleOutline.none => 0,
    SubtitleOutline.thinBorder => _fontSize * 0.12,
    SubtitleOutline.thickBorder => _fontSize * 0.2,
    SubtitleOutline.shadow => _fontSize * 0.06,
  };

  List<Shadow> get _shadows => settings.outline == SubtitleOutline.shadow
      ? [
          Shadow(
            offset: Offset(_fontSize * 0.12, _fontSize * 0.12),
            color: Colors.black,
          ),
        ]
      : const [];

  /// One caption line in the chosen style: an optional
  /// stroke pass under the filled text, so the outline
  /// reads at preview scale the way it reads on a real
  /// caption. [spans] colours part of the line (the
  /// speaker marks); the stroke pass uses the plain
  /// string, as the outline colour does not follow the
  /// per-speaker colours.
  Widget _line(String text, {List<TextSpan>? spans, Color color = Colors.white}) {
    final style = TextStyle(
      fontSize: _fontSize,
      fontWeight: FontWeight.bold,
      color: color,
      shadows: _shadows,
      height: 1.3,
    );
    final Widget filled = spans == null
        ? Text(text, style: style)
        : Text.rich(TextSpan(style: style, children: spans));
    if (_strokeWidth == 0) return filled;
    return Stack(
      children: [
        Text(
          text,
          style: style.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = _strokeWidth
              ..color = Colors.black,
          ),
        ),
        filled,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = settings.hasBackground
        ? Color(
            int.parse(settings.backgroundColor.rgbHex, radix: 16) | 0xFF000000,
          ).withValues(alpha: settings.backgroundOpacity.percent / 100)
        : null;
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF527A8C), Color(0xFF3E7A4E), Color(0xFF20302A)],
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned(
              top: 8,
              right: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'プレビュー (16:9)',
                  style: TextStyle(fontSize: 10, color: Colors.white),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      color: Colors.black.withValues(alpha: 0.45),
                      child: _line(
                        '♪ [字] ニュース・番組テーマ',
                        color: const Color(0xFFFFEB3B),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    color: background,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _line(
                          '[二] 話者A：テレビ並みの字幕 →',
                          spans: const [
                            TextSpan(
                              text: '[二] 話者A',
                              style: TextStyle(color: Color(0xFF80DEEA)),
                            ),
                            TextSpan(text: '：テレビ並みの字幕 →'),
                          ],
                        ),
                        _line('話者B「短い行」'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
