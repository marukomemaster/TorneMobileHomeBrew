/// Subtitle display settings (owner request,
/// 2026-12-02): the stored default for the player's
/// caption toggle, plus the caption style (text size,
/// outline/shadow, background box) the player pins
/// before open as mpv `sub-*` properties. These tests
/// pin the policy — the property mapping, the parse
/// fallbacks, the guarded application — and the
/// notifier's persistence. The design, including the
/// honest limit that libass may override the outline
/// and background on real ARIB captions, lives in
/// ui/player_subtitle_policy.dart.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/player_subtitle_policy.dart';
import 'package:tmhb/ui/subtitle_settings_screen.dart';

/// Lets the notifier's asynchronous restore / write-back settle.
Future<void> flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('subtitle style property mapping', () {
    test('the default settings write nothing', () {
      // The defaults reproduce mpv's own defaults, so
      // the map is empty and a playback start is exactly
      // as it was before this setting existed.
      expect(mpvSubtitleStyleProperties(const SubtitleSettings()), isEmpty);
    });

    test('the text size writes sub-scale only when not medium', () {
      expect(
        mpvSubtitleStyleProperties(
          const SubtitleSettings(textSize: SubtitleTextSize.small),
        ),
        {'sub-scale': '0.8'},
      );
      expect(
        mpvSubtitleStyleProperties(
          const SubtitleSettings(textSize: SubtitleTextSize.large),
        ),
        {'sub-scale': '1.3'},
      );
    });

    test('the outline writes border size and shadow offset', () {
      expect(
        mpvSubtitleStyleProperties(
          const SubtitleSettings(outline: SubtitleOutline.none),
        ),
        {'sub-border-size': '0'},
      );
      expect(
        mpvSubtitleStyleProperties(
          const SubtitleSettings(outline: SubtitleOutline.thinBorder),
        ),
        {'sub-border-size': '1.5'},
      );
      // The thick outline is mpv's default border size:
      // nothing to write.
      expect(
        mpvSubtitleStyleProperties(
          const SubtitleSettings(outline: SubtitleOutline.thickBorder),
        ),
        isEmpty,
      );
      expect(
        mpvSubtitleStyleProperties(
          const SubtitleSettings(outline: SubtitleOutline.shadow),
        ),
        {'sub-border-size': '1', 'sub-shadow-offset': '3'},
      );
    });

    test('a background switches the border style and writes the colour', () {
      expect(
        mpvSubtitleStyleProperties(
          const SubtitleSettings(
            backgroundOpacity: SubtitleBackgroundOpacity.light,
          ),
        ),
        {'sub-border-style': 'background-box', 'sub-bg-color': '#99000000'},
      );
    });

    test('the background colour carries the inverted ASS alpha', () {
      // mpv's subtitle colours follow the ASS alpha
      // convention (00 opaque, FF transparent), so the
      // viewer's opacity maps to the inverted byte.
      expect(
        mpvSubtitleBackgroundColor(
          SubtitleBackgroundColor.black,
          SubtitleBackgroundOpacity.opaque,
        ),
        '#00000000',
      );
      expect(
        mpvSubtitleBackgroundColor(
          SubtitleBackgroundColor.navy,
          SubtitleBackgroundOpacity.light,
        ),
        '#99000040',
      );
      expect(
        mpvSubtitleBackgroundColor(
          SubtitleBackgroundColor.gray,
          SubtitleBackgroundOpacity.standard,
        ),
        '#59404040',
      );
      expect(
        mpvSubtitleBackgroundColor(
          SubtitleBackgroundColor.black,
          SubtitleBackgroundOpacity.strong,
        ),
        '#26000000',
      );
    });

    test('a full combination writes every property in order', () {
      final properties = mpvSubtitleStyleProperties(
        const SubtitleSettings(
          textSize: SubtitleTextSize.large,
          outline: SubtitleOutline.shadow,
          backgroundColor: SubtitleBackgroundColor.navy,
          backgroundOpacity: SubtitleBackgroundOpacity.standard,
        ),
      );
      expect(properties, {
        'sub-scale': '1.3',
        'sub-border-size': '1',
        'sub-shadow-offset': '3',
        'sub-border-style': 'background-box',
        'sub-bg-color': '#59000040',
      });
      expect(properties.keys.toList(), [
        'sub-scale',
        'sub-border-size',
        'sub-shadow-offset',
        'sub-border-style',
        'sub-bg-color',
      ]);
    });
  });

  group('subtitle setting parsing', () {
    test('stored names round-trip', () {
      for (final size in SubtitleTextSize.values) {
        expect(parseSubtitleTextSize(size.name), size);
      }
      for (final outline in SubtitleOutline.values) {
        expect(parseSubtitleOutline(outline.name), outline);
      }
      for (final color in SubtitleBackgroundColor.values) {
        expect(parseSubtitleBackgroundColor(color.name), color);
      }
      for (final opacity in SubtitleBackgroundOpacity.values) {
        expect(parseSubtitleBackgroundOpacity(opacity.name), opacity);
      }
    });

    test('null and unknown names read as the defaults', () {
      // A newer build's value, or corruption, must fall
      // back to the rendering this app has always had,
      // never to an unreviewed style.
      expect(parseSubtitleTextSize(null), SubtitleTextSize.medium);
      expect(parseSubtitleTextSize('huge'), SubtitleTextSize.medium);
      expect(parseSubtitleOutline(null), SubtitleOutline.thickBorder);
      expect(parseSubtitleOutline('glow'), SubtitleOutline.thickBorder);
      expect(parseSubtitleBackgroundColor(null), SubtitleBackgroundColor.black);
      expect(
        parseSubtitleBackgroundColor('red'),
        SubtitleBackgroundColor.black,
      );
      expect(parseSubtitleBackgroundOpacity(null), SubtitleBackgroundOpacity.none);
      expect(
        parseSubtitleBackgroundOpacity('half'),
        SubtitleBackgroundOpacity.none,
      );
    });
  });

  group('guarded subtitle style application', () {
    test('an empty map writes nothing', () async {
      var writes = 0;
      final result = await applySubtitleStyleProperties(
        properties: const {},
        setProperty: (_, _) async => writes++,
      );
      expect(writes, 0);
      expect(result.applied, isEmpty);
      expect(result.rejected, isEmpty);
    });

    test('every property is written in order', () async {
      final written = <String>[];
      final result = await applySubtitleStyleProperties(
        properties: const {'sub-scale': '1.3', 'sub-border-size': '0'},
        setProperty: (name, value) async => written.add('$name=$value'),
      );
      expect(written, ['sub-scale=1.3', 'sub-border-size=0']);
      expect(result.applied, ['sub-scale', 'sub-border-size']);
      expect(result.rejected, isEmpty);
    });

    test('a rejected write is collected, never thrown', () async {
      // The dialogue enhancement's measured failure
      // shape: a property write mpv refuses throws. The
      // application must absorb it per property — the
      // open continues, and the remaining properties
      // still get their writes.
      final written = <String>[];
      final result = await applySubtitleStyleProperties(
        properties: const {
          'sub-scale': '1.3',
          'sub-border-size': '0',
          'sub-shadow-offset': '3',
        },
        setProperty: (name, value) async {
          if (name == 'sub-border-size') {
            throw StateError("Option sub-border-size: isn't supported.");
          }
          written.add(name);
        },
      );
      expect(written, ['sub-scale', 'sub-shadow-offset']);
      expect(result.applied, ['sub-scale', 'sub-shadow-offset']);
      expect(result.rejected, ['sub-border-size']);
    });
  });

  group('SubtitleSettingsNotifier persistence', () {
    late InMemoryKeyValueStore keyValues;

    setUp(() {
      keyValues = InMemoryKeyValueStore();
    });

    ProviderContainer makeContainer() {
      final container = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(keyValues)],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('nothing stored means the defaults', () async {
      final container = makeContainer();
      container.read(subtitleSettingsProvider);
      await flush();
      expect(container.read(subtitleSettingsProvider), const SubtitleSettings());
    });

    test('stored values are restored', () async {
      await keyValues.write('subtitle_default_on', 'true');
      await keyValues.write('subtitle_text_size', 'large');
      await keyValues.write('subtitle_outline', 'shadow');
      await keyValues.write('subtitle_background_color', 'navy');
      await keyValues.write('subtitle_background_opacity', 'standard');
      final container = makeContainer();
      container.read(subtitleSettingsProvider);
      await flush();
      expect(
        container.read(subtitleSettingsProvider),
        const SubtitleSettings(
          defaultOn: true,
          textSize: SubtitleTextSize.large,
          outline: SubtitleOutline.shadow,
          backgroundColor: SubtitleBackgroundColor.navy,
          backgroundOpacity: SubtitleBackgroundOpacity.standard,
        ),
      );
    });

    test('an unknown stored value falls back per field', () async {
      await keyValues.write('subtitle_text_size', 'huge');
      await keyValues.write('subtitle_background_opacity', 'standard');
      final container = makeContainer();
      container.read(subtitleSettingsProvider);
      await flush();
      final settings = container.read(subtitleSettingsProvider);
      expect(settings.textSize, SubtitleTextSize.medium);
      expect(settings.backgroundOpacity, SubtitleBackgroundOpacity.standard);
    });

    test('setters write through to the store', () async {
      final container = makeContainer();
      final notifier = container.read(subtitleSettingsProvider.notifier);
      await flush();

      await notifier.setDefaultOn(true);
      expect(container.read(subtitleSettingsProvider).defaultOn, isTrue);
      expect(await keyValues.read('subtitle_default_on'), 'true');

      await notifier.setTextSize(SubtitleTextSize.small);
      expect(await keyValues.read('subtitle_text_size'), 'small');

      await notifier.setOutline(SubtitleOutline.none);
      expect(await keyValues.read('subtitle_outline'), 'none');

      await notifier.setBackgroundColor(SubtitleBackgroundColor.gray);
      expect(await keyValues.read('subtitle_background_color'), 'gray');

      await notifier.setBackgroundOpacity(SubtitleBackgroundOpacity.opaque);
      expect(await keyValues.read('subtitle_background_opacity'), 'opaque');

      // The other fields survive each single-field write.
      expect(
        container.read(subtitleSettingsProvider),
        const SubtitleSettings(
          defaultOn: true,
          textSize: SubtitleTextSize.small,
          outline: SubtitleOutline.none,
          backgroundColor: SubtitleBackgroundColor.gray,
          backgroundOpacity: SubtitleBackgroundOpacity.opaque,
        ),
      );
    });

    test('reset restores and stores the defaults', () async {
      final container = makeContainer();
      final notifier = container.read(subtitleSettingsProvider.notifier);
      await flush();
      await notifier.setDefaultOn(true);
      await notifier.setTextSize(SubtitleTextSize.large);

      await notifier.reset();
      expect(container.read(subtitleSettingsProvider), const SubtitleSettings());
      expect(await keyValues.read('subtitle_default_on'), 'false');
      expect(await keyValues.read('subtitle_text_size'), 'medium');
    });
  });

  group('subtitle settings screen', () {
    Future<void> pumpScreen(
      WidgetTester tester,
      InMemoryKeyValueStore keyValues,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [keyValueStoreProvider.overrideWithValue(keyValues)],
          child: const MaterialApp(home: SubtitleSettingsScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('the defaults are shown, preview included', (tester) async {
      await pumpScreen(tester, InMemoryKeyValueStore());
      expect(find.text('字幕表示設定'), findsOneWidget);
      // The preview draws an outlined line as two texts
      // (stroke pass + fill pass), so the sample line is
      // found more than once by design.
      expect(find.text('話者B「短い行」'), findsWidgets);
      final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
      expect(tile.value, isFalse);
      final sizeButton = tester.widget<SegmentedButton<SubtitleTextSize>>(
        find.byType(SegmentedButton<SubtitleTextSize>),
      );
      expect(sizeButton.selected, {SubtitleTextSize.medium});
    });

    testWidgets('stored choices are the ones shown', (tester) async {
      final keyValues = InMemoryKeyValueStore();
      await keyValues.write('subtitle_default_on', 'true');
      await keyValues.write('subtitle_text_size', 'large');
      await keyValues.write('subtitle_outline', 'shadow');
      await keyValues.write('subtitle_background_opacity', 'standard');
      await pumpScreen(tester, keyValues);
      await tester.pump();
      final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
      expect(tile.value, isTrue);
      final sizeButton = tester.widget<SegmentedButton<SubtitleTextSize>>(
        find.byType(SegmentedButton<SubtitleTextSize>),
      );
      expect(sizeButton.selected, {SubtitleTextSize.large});
      final shadowChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, '影（右下）'),
      );
      expect(shadowChip.selected, isTrue);
      final opacityChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, '標準 (65%)'),
      );
      expect(opacityChip.selected, isTrue);
    });

    testWidgets('toggling the default switch persists it', (tester) async {
      final keyValues = InMemoryKeyValueStore();
      await pumpScreen(tester, keyValues);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SubtitleSettingsScreen)),
      );

      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(container.read(subtitleSettingsProvider).defaultOn, isTrue);
      expect(await keyValues.read('subtitle_default_on'), 'true');
    });

    testWidgets('choosing a text size and an opacity persists them', (
      tester,
    ) async {
      final keyValues = InMemoryKeyValueStore();
      await pumpScreen(tester, keyValues);

      await tester.tap(find.text('大'));
      await tester.pumpAndSettle();
      expect(await keyValues.read('subtitle_text_size'), 'large');

      await tester.tap(find.text('薄め (40%)'));
      await tester.pumpAndSettle();
      expect(await keyValues.read('subtitle_background_opacity'), 'light');
    });

    testWidgets('the reset action restores the defaults', (tester) async {
      final keyValues = InMemoryKeyValueStore();
      await keyValues.write('subtitle_default_on', 'true');
      await keyValues.write('subtitle_text_size', 'large');
      await pumpScreen(tester, keyValues);
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SubtitleSettingsScreen)),
      );
      expect(container.read(subtitleSettingsProvider).defaultOn, isTrue);

      await tester.tap(find.text('初期設定に戻す'));
      await tester.pumpAndSettle();
      expect(container.read(subtitleSettingsProvider), const SubtitleSettings());
      expect(await keyValues.read('subtitle_default_on'), 'false');
      expect(await keyValues.read('subtitle_text_size'), 'medium');
    });

    test('the settings list summary names the default and the size', () {
      expect(
        subtitleSettingsSummary(const SubtitleSettings()),
        '既定：オフ / 文字サイズ：中',
      );
      expect(
        subtitleSettingsSummary(
          const SubtitleSettings(
            defaultOn: true,
            textSize: SubtitleTextSize.large,
          ),
        ),
        '既定：オン / 文字サイズ：大',
      );
    });
  });
}
