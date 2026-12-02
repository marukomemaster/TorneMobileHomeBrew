/// Startup screen setting (owner request, 2026-12-02):
/// which of the shell's tabs a cold start opens on.
/// These tests pin the policy — the parse fallbacks and
/// the tab index mapping — the settings notifier's
/// persistence, and the tab notifier's startup
/// application, including the rule that a tab the
/// viewer already picked is never overridden by the
/// stored choice landing late. The design lives in
/// ui/startup_screen_policy.dart.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/startup_screen_policy.dart';

/// Lets the notifiers' asynchronous restore settle.
Future<void> flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('parse', () {
    test('nothing stored reads as home', () {
      expect(parseStartupScreen(null), StartupScreen.home);
      expect(parseStartupScreen(''), StartupScreen.home);
    });

    test('an unknown name reads as home', () {
      expect(parseStartupScreen('garbage'), StartupScreen.home);
      // The settings tab exists in the shell but is not
      // a startup choice (see the policy).
      expect(parseStartupScreen('settings'), StartupScreen.home);
    });

    test('every choice round-trips by name', () {
      for (final screen in StartupScreen.values) {
        expect(parseStartupScreen(screen.name), screen);
      }
    });
  });

  group('tab mapping', () {
    test('each choice maps to its AppTabs index', () {
      expect(StartupScreen.home.tabIndex, AppTabs.home);
      expect(StartupScreen.live.tabIndex, AppTabs.live);
      expect(StartupScreen.schedules.tabIndex, AppTabs.schedules);
      expect(StartupScreen.titles.tabIndex, AppTabs.titles);
      expect(StartupScreen.epg.tabIndex, AppTabs.epg);
    });

    test('startupTabIndexFor parses and maps in one step', () {
      expect(startupTabIndexFor(null), AppTabs.home);
      expect(startupTabIndexFor('titles'), AppTabs.titles);
      expect(startupTabIndexFor('garbage'), AppTabs.home);
    });
  });

  group('startup screen notifier', () {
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

    test('nothing stored starts from home', () async {
      final container = makeContainer();
      container.read(startupScreenProvider);
      await flush();
      expect(container.read(startupScreenProvider), StartupScreen.home);
    });

    test('a stored choice is restored', () async {
      await keyValues.write(startupScreenStorageKey, 'epg');
      final container = makeContainer();
      container.read(startupScreenProvider);
      await flush();
      expect(container.read(startupScreenProvider), StartupScreen.epg);
    });

    test('an unknown stored name falls back to home', () async {
      await keyValues.write(startupScreenStorageKey, 'from-a-newer-build');
      final container = makeContainer();
      container.read(startupScreenProvider);
      await flush();
      expect(container.read(startupScreenProvider), StartupScreen.home);
    });

    test('select stores the choice by name', () async {
      final container = makeContainer();
      await container
          .read(startupScreenProvider.notifier)
          .select(StartupScreen.titles);
      expect(container.read(startupScreenProvider), StartupScreen.titles);
      expect(await keyValues.read(startupScreenStorageKey), 'titles');
    });
  });

  group('initial tab', () {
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

    test('nothing stored opens on the home tab', () async {
      final container = makeContainer();
      container.read(tabIndexProvider);
      await flush();
      expect(container.read(tabIndexProvider), AppTabs.home);
    });

    test('a stored choice opens on its tab', () async {
      await keyValues.write(startupScreenStorageKey, 'titles');
      final container = makeContainer();
      container.read(tabIndexProvider);
      await flush();
      expect(container.read(tabIndexProvider), AppTabs.titles);
    });

    test('an unknown stored name opens on the home tab', () async {
      await keyValues.write(startupScreenStorageKey, 'garbage');
      final container = makeContainer();
      container.read(tabIndexProvider);
      await flush();
      expect(container.read(tabIndexProvider), AppTabs.home);
    });

    test('a tab the viewer already picked is not overridden', () async {
      await keyValues.write(startupScreenStorageKey, 'epg');
      final container = makeContainer();
      container.read(tabIndexProvider);
      // The viewer moves before the startup read lands;
      // their pick stands (see TabIndexNotifier).
      container.read(tabIndexProvider.notifier).select(AppTabs.live);
      await flush();
      expect(container.read(tabIndexProvider), AppTabs.live);
    });

    test('changing the setting does not move the current tab', () async {
      await keyValues.write(startupScreenStorageKey, 'epg');
      final container = makeContainer();
      container.read(tabIndexProvider);
      await flush();
      expect(container.read(tabIndexProvider), AppTabs.epg);
      // The choice applies from the next launch; the tab
      // on screen stays where it is.
      await container
          .read(startupScreenProvider.notifier)
          .select(StartupScreen.live);
      await flush();
      expect(container.read(tabIndexProvider), AppTabs.epg);
    });
  });
}
