/// The torne-style reskin's gate (owner request 2026-12-01,
/// stage 1): the look applies to the standard Android
/// edition only. The TV edition is an Android build too, so
/// both halves of the gate are pinned here — dropping either
/// one would reskin a build the owner said to leave alone.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/ui/torne_style_policy.dart';

void main() {
  group('useTorneStyle', () {
    test('applies on the standard Android edition', () {
      expect(useTorneStyle(isTvVariant: false, isAndroid: true), isTrue);
    });

    test('does not apply on the TV edition (also Android)', () {
      expect(useTorneStyle(isTvVariant: true, isAndroid: true), isFalse);
    });

    test('does not apply on standard non-Android builds', () {
      expect(useTorneStyle(isTvVariant: false, isAndroid: false), isFalse);
    });

    test('does not apply on a TV non-Android combination', () {
      expect(useTorneStyle(isTvVariant: true, isAndroid: false), isFalse);
    });
  });

  group('TornePalette', () {
    test('every button ramp runs light to deep', () {
      final ramps = [
        TornePalette.tvBlue,
        TornePalette.videoOrange,
        TornePalette.guidePurple,
        TornePalette.searchOlive,
        TornePalette.rankingPink,
        TornePalette.scheduleRed,
        TornePalette.autoRecordTeal,
        TornePalette.settingsGreen,
      ];
      for (final ramp in ramps) {
        expect(ramp, hasLength(3));
        final lightness = ramp
            .map((c) => HSLColor.fromColor(c).lightness)
            .toList();
        expect(
          lightness[0],
          greaterThan(lightness[1]),
          reason: 'ramp $ramp must start at its lightest tint',
        );
        expect(lightness[1], greaterThan(lightness[2]));
      }
    });
  });
}
