/// Dialogue enhancement (owner request, 2026-11-30): an
/// optional mpv equalizer chain that tilts the sound
/// toward the speech band. The failure it answers is
/// movies whose background music comes through clearly
/// while the dialogue is barely audible; the volume
/// boost cannot fix it, because it raises everything
/// together and leaves the dialogue-to-music ratio
/// unchanged. A first version pinned dynaudnorm, which
/// the bundled libmpv builds do not contain (measured
/// start failure on Windows, 2026-11-30) — equalizer is
/// the one audio filter every bundled build carries.
/// These tests pin the policy (the filter string, the
/// off path writing nothing, the guarded application,
/// the platform gate), the notifier's persistence, and
/// the settings wiring. The design and the build survey
/// live in ui/player_dialogue_policy.dart.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/variant.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/player_dialogue_policy.dart';
import 'package:tmhb/ui/settings_screen.dart';

/// Lets the notifier's asynchronous restore / write-back settle.
Future<void> flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('dialogue enhancement policy', () {
    test('the filter is the equalizer speech-band chain', () {
      expect(
        mpvDialogueEnhanceFilter,
        'equalizer=f=300:t=q:w=1:g=-3,equalizer=f=3000:t=q:w=1:g=5',
      );
    });

    test('the filter names no filter the bundled builds lack', () {
      // Regression pin (measured on Windows, 2026-11-30):
      // the bundled libmpv builds enable only the
      // overlay and equalizer libavfilter filters, so
      // dynaudnorm — the first version's filter — made
      // mpv reject the af write and aborted the start.
      expect(mpvDialogueEnhanceFilter, isNot(contains('dynaudnorm')));
      expect(mpvDialogueEnhanceFilter, isNot(contains('loudnorm')));
    });

    test('only an enabled enhancement sets the audio filter', () {
      expect(mpvAudioFilterPropertyFor(true), mpvDialogueEnhanceFilter);
      // Off writes nothing: the audio chain stays exactly
      // as it was before the setting existed.
      expect(mpvAudioFilterPropertyFor(false), isNull);
    });

    test('the setting is offered on Android and the desktop platforms', () {
      expect(
        showsDialogueEnhanceSetting(
          isAndroid: true,
          isMacOS: false,
          isLinux: false,
          isWindows: false,
        ),
        isTrue,
      );
      // Windows: the platform of the owner's quiet-dialogue
      // movie report (2026-11-30).
      expect(
        showsDialogueEnhanceSetting(
          isAndroid: false,
          isMacOS: false,
          isLinux: false,
          isWindows: true,
        ),
        isTrue,
      );
      expect(
        showsDialogueEnhanceSetting(
          isAndroid: false,
          isMacOS: true,
          isLinux: false,
          isWindows: false,
        ),
        isTrue,
      );
      expect(
        showsDialogueEnhanceSetting(
          isAndroid: false,
          isMacOS: false,
          isLinux: true,
          isWindows: false,
        ),
        isTrue,
      );
    });

    test('off applies nothing and reports notRequested', () async {
      var writes = 0;
      final result = await applyDialogueEnhanceFilter(
        enabled: false,
        setAudioFilter: (_) async => writes++,
      );
      expect(result, DialogueFilterApplication.notRequested);
      expect(writes, 0);
    });

    test('on writes the filter and reports applied', () async {
      String? written;
      final result = await applyDialogueEnhanceFilter(
        enabled: true,
        setAudioFilter: (filter) async => written = filter,
      );
      expect(result, DialogueFilterApplication.applied);
      expect(written, mpvDialogueEnhanceFilter);
    });

    test('a rejected write reports rejected instead of throwing', () async {
      // The measured dynaudnorm failure shape: mpv
      // refuses the af value and the property write
      // throws. The application must absorb that — the
      // open continues without the filter.
      final result = await applyDialogueEnhanceFilter(
        enabled: true,
        setAudioFilter: (_) async =>
            throw StateError("Option af: 'dynaudnorm' isn't supported."),
      );
      expect(result, DialogueFilterApplication.rejected);
    });

    test('the setting is not offered on iOS', () {
      // iOS is the platform where every steering flag is
      // false; it stays without the choice (unmeasured
      // there, outside the report's scope) — the same
      // gate as the volume boost's.
      expect(
        showsDialogueEnhanceSetting(
          isAndroid: false,
          isMacOS: false,
          isLinux: false,
          isWindows: false,
        ),
        isFalse,
      );
    });
  });

  group('DialogueEnhanceNotifier persistence', () {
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

    test('nothing stored means off', () async {
      final container = makeContainer();
      container.read(dialogueEnhanceProvider);
      await flush();
      expect(container.read(dialogueEnhanceProvider), isFalse);
    });

    test('a stored on is restored', () async {
      await keyValues.write('dialogue_enhance_enabled', 'true');
      final container = makeContainer();
      container.read(dialogueEnhanceProvider);
      await flush();
      expect(container.read(dialogueEnhanceProvider), isTrue);
    });

    test('an unknown stored value falls back to off', () async {
      await keyValues.write('dialogue_enhance_enabled', 'yes');
      final container = makeContainer();
      container.read(dialogueEnhanceProvider);
      await flush();
      expect(container.read(dialogueEnhanceProvider), isFalse);
    });

    test('set writes the flag through to the store', () async {
      final container = makeContainer();
      final notifier = container.read(dialogueEnhanceProvider.notifier);
      await notifier.set(true);
      expect(container.read(dialogueEnhanceProvider), isTrue);
      expect(await keyValues.read('dialogue_enhance_enabled'), 'true');

      await notifier.set(false);
      expect(container.read(dialogueEnhanceProvider), isFalse);
      expect(await keyValues.read('dialogue_enhance_enabled'), 'false');
    });
  });

  group('settings screen dialogue enhancement setting', () {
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
          child: const MaterialApp(
            home: Scaffold(body: DialogueEnhanceSetting()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('off is the default shown', (tester) async {
      await pumpSetting(tester, InMemoryKeyValueStore());
      expect(find.text('セリフを聞きやすく'), findsOneWidget);
      final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
      expect(tile.value, isFalse);
    });

    testWidgets('a saved on is the one shown', (tester) async {
      final keyValues = InMemoryKeyValueStore();
      await keyValues.write('dialogue_enhance_enabled', 'true');
      await pumpSetting(tester, keyValues);
      await tester.pump();
      final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
      expect(tile.value, isTrue);
    });

    testWidgets('toggling the switch persists it', (tester) async {
      final keyValues = InMemoryKeyValueStore();
      await pumpSetting(tester, keyValues);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DialogueEnhanceSetting)),
      );

      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(container.read(dialogueEnhanceProvider), isTrue);
      expect(await keyValues.read('dialogue_enhance_enabled'), 'true');

      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(container.read(dialogueEnhanceProvider), isFalse);
      expect(await keyValues.read('dialogue_enhance_enabled'), 'false');
    });
  });
}
