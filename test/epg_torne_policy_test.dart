/// The torne-style programme guide (owner request
/// 2026-12-01, stage 2): the rainbow ruler's hourly
/// colours, the pastel genre tiles, and — at the widget
/// level — that the guide paints them only where the
/// reskin is in force, with the frame priority (reserved
/// red over on-air) untouched.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/epg_genre.dart';
import 'package:tmhb/ui/epg_screen.dart';
import 'package:tmhb/ui/epg_torne_policy.dart';
import 'package:tmhb/ui/torne_style_policy.dart';

void main() {
  group('epgRulerHourColor', () {
    test('runs the hue wheel once around the clock', () {
      expect(epgRulerHourColor(0), HSLColor.fromAHSL(1, 0, 0.65, 0.74).toColor());
      expect(
        epgRulerHourColor(6),
        HSLColor.fromAHSL(1, 90, 0.65, 0.74).toColor(),
      );
      expect(
        epgRulerHourColor(12),
        HSLColor.fromAHSL(1, 180, 0.65, 0.74).toColor(),
      );
      expect(
        epgRulerHourColor(18),
        HSLColor.fromAHSL(1, 270, 0.65, 0.74).toColor(),
      );
      // The wheel closes: hour 24 is hour 0 again, and
      // out-of-range hours wrap instead of throwing.
      expect(epgRulerHourColor(24), epgRulerHourColor(0));
      expect(epgRulerHourColor(-1), epgRulerHourColor(23));
      // Neighbouring hours differ.
      expect(epgRulerHourColor(19), isNot(epgRulerHourColor(20)));
    });
  });

  group('epgTorneGenreColor', () {
    test('paints the official impression pastels', () {
      expect(epgTorneGenreColor(3), const Color(0xFFD6EBFF)); // ドラマ: pale blue
      expect(epgTorneGenreColor(0), const Color(0xFFEFF3F7)); // ニュース: near-white
      expect(epgTorneGenreColor(7), const Color(0xFFFFDCE8)); // アニメ: pink
    });

    test('covers exactly the genres the classic table colours', () {
      for (var g = 0; g <= 15; g++) {
        expect(
          epgTorneGenreColor(g) != null,
          epgGenreColor(g) != null,
          reason: 'genre $g',
        );
      }
      expect(epgTorneGenreColor(null), isNull);
    });

    test('every pastel stays a light text background', () {
      for (var g = 0; g <= 15; g++) {
        final color = epgTorneGenreColor(g);
        if (color == null) continue;
        expect(
          color.computeLuminance(),
          greaterThan(0.6),
          reason: 'genre $g pastel must stay light for dark text',
        );
      }
    });
  });

  group('torne tile colours', () {
    const fallback = Color(0xFFDDDDDD);
    const accent = Color(0xFF0288D1);

    test('a resting tile is its pastel; a colourless genre falls back', () {
      expect(
        epgTorneGenreTileColor(genreLevel1: 3, fallback: fallback),
        const Color(0xFFD6EBFF),
      );
      expect(
        epgTorneGenreTileColor(genreLevel1: null, fallback: fallback),
        fallback,
      );
      expect(
        epgTorneGenreTileColor(genreLevel1: 14, fallback: fallback),
        fallback,
      );
    });

    test('an on-air tile deepens its pastel with the genre colour', () {
      final onAir = epgTorneOnAirTileColor(
        genreLevel1: 3,
        fallback: fallback,
        accent: accent,
      );
      expect(onAir, isNot(const Color(0xFFD6EBFF)));
      expect(
        onAir,
        Color.alphaBlend(
          epgGenreColor(3)!.withAlpha(
            (epgTorneOnAirBlendStrength * 255).round(),
          ),
          const Color(0xFFD6EBFF),
        ),
      );
      // Deepened means darker than the resting pastel.
      expect(
        onAir.computeLuminance(),
        lessThan(const Color(0xFFD6EBFF).computeLuminance()),
      );
    });

    test('an on-air colourless tile blends the accent over the fallback', () {
      expect(
        epgTorneOnAirTileColor(
          genreLevel1: null,
          fallback: fallback,
          accent: accent,
        ),
        Color.alphaBlend(accent.withAlpha((0.28 * 255).round()), fallback),
      );
    });
  });

  group('the torne guide at the widget level', () {
    const reg = RegisteredNasne(
      host: '192.0.2.1',
      udn: 'uuid:test',
      friendlyName: 'nasne',
      macAddr: '00:11:22:33:44:55',
    );
    const channel = Channel(
      broadcastingType: 2,
      networkId: 1,
      transportStreamId: 1,
      serviceId: 1,
      serviceType: 1,
      channelNumber: 11,
      serviceName: 'テストテレビ',
    );

    Future<void> pumpGuide(WidgetTester tester, {required bool torne}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final now = DateTime.now().toUtc();
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          EpgServiceGuide(
            channel: channel,
            events: [
              EpgEvent(
                eventId: 1,
                start: now.subtract(const Duration(minutes: 10)),
                duration: const Duration(minutes: 40),
                title: '夕方のドラマ',
                genreLevel1: 3,
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            torneStyleProvider.overrideWithValue(torne),
            registrationStoreProvider.overrideWithValue(
              InMemoryRegistrationStore(const [reg]),
            ),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider.overrideWith(
              (ref, r) async => const <int, List<int>>{},
            ),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('paints the rainbow ruler and the deepened drama pastel '
        'for the on-air tile', (tester) async {
      await pumpGuide(tester, torne: true);

      // The rainbow band: an hour segment of the current
      // hour's colour is in the ruler.
      final hour = DateTime.now().toUtc().add(const Duration(hours: 9)).hour;
      expect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == epgRulerHourColor(hour),
        ),
        findsWidgets,
      );
      // The on-air drama tile is the deepened pastel, not
      // the resting one and not the classic blend.
      final tile = find.ancestor(
        of: find.text('夕方のドラマ'),
        matching: find.byType(Material),
      );
      expect(tile, findsWidgets);
      final material = tester.widget<Material>(tile.first);
      final scheme = Theme.of(
        tester.element(find.text('夕方のドラマ')),
      ).colorScheme;
      expect(
        material.color,
        epgTorneOnAirTileColor(
          genreLevel1: 3,
          fallback: scheme.surfaceContainerHighest,
          accent: scheme.primary,
        ),
      );
      expect(material.color, isNot(epgTorneGenreColor(3)));
    });

    testWidgets('without the reskin neither the band nor the pastel '
        'appears', (tester) async {
      await pumpGuide(tester, torne: false);

      final hour = DateTime.now().toUtc().add(const Duration(hours: 9)).hour;
      expect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == epgRulerHourColor(hour),
        ),
        findsNothing,
      );
      final tile = find.ancestor(
        of: find.text('夕方のドラマ'),
        matching: find.byType(Material),
      );
      final material = tester.widget<Material>(tile.first);
      expect(material.color, isNot(epgTorneGenreColor(3)));
    });
  });
}
