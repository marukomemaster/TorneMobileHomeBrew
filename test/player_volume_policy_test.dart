/// Playback volume boost (owner request, 2026-11-30):
/// how far past the usual 100% a playback may start. The
/// failure it answers is recordings — movies above all —
/// playing far quieter than everything else on the
/// Windows build; the built-in media_kit_video controls
/// clamp every volume adjustment to 0–100, so the reach
/// past that is a settings choice the player applies
/// before open, on top of an mpv `volume-max` raised to
/// the boost ceiling. These tests pin the policy (the
/// levels, the stored form, the mpv properties, the
/// platform gate), the notifier's persistence, and the
/// settings wiring. The design lives in
/// ui/player_volume_policy.dart.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/variant.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/player_volume_policy.dart';
import 'package:tmhb/ui/settings_screen.dart';

/// Lets the notifier's asynchronous restore / write-back settle.
Future<void> flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('volume boost policy', () {
    test('the levels are none and 125 / 150 / 175 / 200 percent', () {
      expect(VolumeBoost.values, [
        VolumeBoost.none,
        VolumeBoost.x125,
        VolumeBoost.x150,
        VolumeBoost.x175,
        VolumeBoost.x200,
      ]);
      expect(VolumeBoost.none.volume, 100);
      expect(VolumeBoost.x125.volume, 125);
      expect(VolumeBoost.x150.volume, 150);
      expect(VolumeBoost.x175.volume, 175);
      expect(VolumeBoost.x200.volume, 200);
      expect(VolumeBoost.x200.volume, maxPlaybackVolume);
    });

    test('parse reads the stored enum name', () {
      expect(parseVolumeBoost('none'), VolumeBoost.none);
      expect(parseVolumeBoost('x125'), VolumeBoost.x125);
      expect(parseVolumeBoost('x150'), VolumeBoost.x150);
      expect(parseVolumeBoost('x175'), VolumeBoost.x175);
      expect(parseVolumeBoost('x200'), VolumeBoost.x200);
    });

    test('parse falls back to none for anything unknown', () {
      expect(parseVolumeBoost(null), VolumeBoost.none);
      expect(parseVolumeBoost(''), VolumeBoost.none);
      expect(parseVolumeBoost('x300'), VolumeBoost.none);
      expect(parseVolumeBoost('150'), VolumeBoost.none);
    });

    test('only a real boost sets the starting volume', () {
      expect(mpvVolumePropertyFor(VolumeBoost.none), isNull);
      expect(mpvVolumePropertyFor(VolumeBoost.x125), '125');
      expect(mpvVolumePropertyFor(VolumeBoost.x150), '150');
      expect(mpvVolumePropertyFor(VolumeBoost.x175), '175');
      expect(mpvVolumePropertyFor(VolumeBoost.x200), '200');
    });

    test('the volume-max ceiling matches the loudest level', () {
      expect(mpvVolumeMaxProperty, '200');
      expect(double.parse(mpvVolumeMaxProperty), maxPlaybackVolume);
    });

    test('every level has a label and a description', () {
      for (final boost in VolumeBoost.values) {
        expect(boost.shortLabel, isNotEmpty);
        expect(boost.description, isNotEmpty);
      }
      expect(VolumeBoost.none.shortLabel, 'なし');
      expect(VolumeBoost.x150.shortLabel, '150%');
    });

    test('the setting is offered on Android and the desktop platforms', () {
      expect(
        showsVolumeBoostSetting(
          isAndroid: true,
          isMacOS: false,
          isLinux: false,
          isWindows: false,
        ),
        isTrue,
      );
      // Windows: the platform of the owner's quiet-movie
      // report (2026-11-30).
      expect(
        showsVolumeBoostSetting(
          isAndroid: false,
          isMacOS: false,
          isLinux: false,
          isWindows: true,
        ),
        isTrue,
      );
      expect(
        showsVolumeBoostSetting(
          isAndroid: false,
          isMacOS: true,
          isLinux: false,
          isWindows: false,
        ),
        isTrue,
      );
      expect(
        showsVolumeBoostSetting(
          isAndroid: false,
          isMacOS: false,
          isLinux: true,
          isWindows: false,
        ),
        isTrue,
      );
    });

    test('the setting is not offered on iOS', () {
      // iOS is the platform where every steering flag is
      // false; it stays without the choice (unmeasured
      // there, outside the report's scope).
      expect(
        showsVolumeBoostSetting(
          isAndroid: false,
          isMacOS: false,
          isLinux: false,
          isWindows: false,
        ),
        isFalse,
      );
    });
  });

  group('VolumeBoostNotifier persistence', () {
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

    test('nothing stored means no boost', () async {
      final container = makeContainer();
      container.read(volumeBoostProvider);
      await flush();
      expect(container.read(volumeBoostProvider), VolumeBoost.none);
    });

    test('a stored level is restored', () async {
      await keyValues.write('volume_boost', 'x150');
      final container = makeContainer();
      container.read(volumeBoostProvider);
      await flush();
      expect(container.read(volumeBoostProvider), VolumeBoost.x150);
    });

    test('an unknown stored value falls back to no boost', () async {
      await keyValues.write('volume_boost', 'x300');
      final container = makeContainer();
      container.read(volumeBoostProvider);
      await flush();
      expect(container.read(volumeBoostProvider), VolumeBoost.none);
    });

    test('set writes the level name through to the store', () async {
      final container = makeContainer();
      final notifier = container.read(volumeBoostProvider.notifier);
      await notifier.set(VolumeBoost.x200);
      expect(container.read(volumeBoostProvider), VolumeBoost.x200);
      expect(await keyValues.read('volume_boost'), 'x200');

      await notifier.set(VolumeBoost.none);
      expect(container.read(volumeBoostProvider), VolumeBoost.none);
      expect(await keyValues.read('volume_boost'), 'none');
    });
  });

  group('settings screen volume boost setting', () {
    Future<void> pumpSetting(
      WidgetTester tester,
      InMemoryKeyValueStore keyValues,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            keyValueStoreProvider.overrideWithValue(keyValues),
            appVariantProvider.overrideWithValue(AppVariant.standard),
          ],
          child: const MaterialApp(home: Scaffold(body: VolumeBoostSetting())),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('no boost is the default shown', (tester) async {
      await pumpSetting(tester, InMemoryKeyValueStore());
      expect(find.text('音量ブースト'), findsWidgets);
      expect(find.text('なし'), findsOneWidget);
    });

    testWidgets('a saved level is the one shown', (tester) async {
      final keyValues = InMemoryKeyValueStore();
      await keyValues.write('volume_boost', 'x200');
      await pumpSetting(tester, keyValues);
      await tester.pump();
      expect(find.text('200%'), findsOneWidget);
    });

    testWidgets('picking a level in the dialog persists it', (tester) async {
      final keyValues = InMemoryKeyValueStore();
      await pumpSetting(tester, keyValues);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(VolumeBoostSetting)),
      );

      await tester.tap(find.text('なし'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.text('150%').last);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(container.read(volumeBoostProvider), VolumeBoost.x150);
      expect(await keyValues.read('volume_boost'), 'x150');
    });
  });
}
