/// The live player's all-channel programme strip
/// (owner request 2026-12-03): the pure decisions —
/// where the strip may stand, which programme a card
/// shows under the 今 / 次 switch, when a resolved set
/// has gone stale, how far the strip stands above the
/// controls' bottom bars, and where it scrolls to bring
/// the watched channel to the front.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/ui/player_channel_strip_policy.dart';
import 'package:tmhb/ui/player_portrait_policy.dart';

PlayerLiveProgramme _programme({
  required DateTime start,
  required DateTime end,
  bool withNext = true,
}) {
  return PlayerLiveProgramme(
    title: '現在の番組',
    start: start,
    end: end,
    broadcastingType: 2,
    serviceId: 100,
    nextTitle: withNext ? '次の番組' : null,
    nextStart: withNext ? end : null,
    nextEnd: withNext ? end.add(const Duration(minutes: 30)) : null,
  );
}

void main() {
  group('useChannelStrip', () {
    test('stands on a plain zappable viewing', () {
      expect(
        useChannelStrip(
          canZap: true,
          tvVariant: false,
          listPanelShown: false,
          inPictureInPicture: false,
          interrupted: false,
        ),
        isTrue,
      );
    });

    test('every other owner of the picture suppresses it', () {
      bool gate({
        bool canZap = true,
        bool tvVariant = false,
        bool listPanelShown = false,
        bool inPictureInPicture = false,
        bool interrupted = false,
      }) => useChannelStrip(
        canZap: canZap,
        tvVariant: tvVariant,
        listPanelShown: listPanelShown,
        inPictureInPicture: inPictureInPicture,
        interrupted: interrupted,
      );
      expect(gate(canZap: false), isFalse);
      expect(gate(tvVariant: true), isFalse);
      expect(gate(listPanelShown: true), isFalse);
      expect(gate(inPictureInPicture: true), isFalse);
      expect(gate(interrupted: true), isFalse);
    });
  });

  group('stripCardProgramme', () {
    final start = DateTime(2026, 12, 3, 4, 0);
    final end = DateTime(2026, 12, 3, 4, 30);

    test('the current mode shows the programme on air', () {
      final card = stripCardProgramme(
        _programme(start: start, end: end),
        ChannelStripProgrammeMode.current,
      );
      expect(card.title, '現在の番組');
      expect(card.start, start);
      expect(card.end, end);
    });

    test('the next mode shows the following programme', () {
      final card = stripCardProgramme(
        _programme(start: start, end: end),
        ChannelStripProgrammeMode.next,
      );
      expect(card.title, '次の番組');
      expect(card.start, end);
      expect(card.end, end.add(const Duration(minutes: 30)));
    });

    test('no following programme in the guide reads as empty', () {
      final card = stripCardProgramme(
        _programme(start: start, end: end, withNext: false),
        ChannelStripProgrammeMode.next,
      );
      expect(card.title, isNull);
      expect(card.start, isNull);
      expect(card.end, isNull);
    });

    test('no programme at all reads as empty in both modes', () {
      for (final mode in ChannelStripProgrammeMode.values) {
        final card = stripCardProgramme(null, mode);
        expect(card.title, isNull);
        expect(card.start, isNull);
        expect(card.end, isNull);
      }
    });
  });

  group('stripCardTimeLabel', () {
    test('a span renders as its JST wall-clock ends', () {
      expect(
        stripCardTimeLabel(
          DateTime.utc(2026, 12, 2, 19, 0),
          DateTime.utc(2026, 12, 2, 19, 30),
        ),
        '04:00–04:30',
      );
    });

    test('a missing span renders empty', () {
      expect(stripCardTimeLabel(null, null), '');
      expect(stripCardTimeLabel(DateTime(2026), null), '');
    });
  });

  group('channelStripBandLabel', () {
    test('the measured bands carry the live list wording', () {
      expect(channelStripBandLabel(2), '地デジ');
      expect(channelStripBandLabel(3), 'BS');
      expect(channelStripBandLabel(4), 'CS');
    });

    test('an unrecognised band carries no label', () {
      expect(channelStripBandLabel(null), isNull);
      expect(channelStripBandLabel(9), isNull);
    });
  });

  group('channelStripProgrammesStale', () {
    final now = DateTime(2026, 12, 3, 4, 15);

    test('nothing resolved yet is stale', () {
      expect(channelStripProgrammesStale(null, now), isTrue);
    });

    test('a programme still on air is fresh', () {
      final programmes = [
        _programme(
          start: now.subtract(const Duration(minutes: 10)),
          end: now.add(const Duration(minutes: 20)),
        ),
        null,
      ];
      expect(channelStripProgrammesStale(programmes, now), isFalse);
    });

    test('a programme whose end has passed is stale', () {
      final programmes = [
        _programme(
          start: now.subtract(const Duration(minutes: 40)),
          end: now.subtract(const Duration(minutes: 10)),
        ),
      ];
      expect(channelStripProgrammesStale(programmes, now), isTrue);
    });

    test('a resolution that found nothing anywhere is stale', () {
      expect(channelStripProgrammesStale([null, null], now), isTrue);
    });

    test('an empty channel set is not stale', () {
      expect(channelStripProgrammesStale(const [], now), isFalse);
    });
  });

  group('strip bottom clearance', () {
    test('material: the strip clears the higher of the seek bar '
        'container and the button bar', () {
      // The app's non-fullscreen live geometry: the seek
      // bar lifted 12 over a zero inset, its touch
      // container 48 tall; the button bar 56 tall at the
      // edge. The seek container reaches higher.
      expect(
        materialChannelStripBottomClearance(
          columnPaddingBottom: 0,
          seekBarMarginBottom: 12,
          seekBarContainerHeight: 48,
          bottomButtonBarMarginBottom: 0,
          buttonBarHeight: 56,
        ),
        12 + 48 + channelStripControlsGap,
      );
      // A button bar lifted on its own margin overtakes
      // the seek container instead.
      expect(
        materialChannelStripBottomClearance(
          columnPaddingBottom: 0,
          seekBarMarginBottom: 0,
          seekBarContainerHeight: 36,
          bottomButtonBarMarginBottom: 24,
          buttonBarHeight: 56,
        ),
        24 + 56 + channelStripControlsGap,
      );
      // A fullscreen safe-area padding lifts both.
      expect(
        materialChannelStripBottomClearance(
          columnPaddingBottom: 24,
          seekBarMarginBottom: 0,
          seekBarContainerHeight: 36,
          bottomButtonBarMarginBottom: 0,
          buttonBarHeight: 56,
        ),
        24 + 56 + channelStripControlsGap,
      );
    });

    test('desktop: the strip clears the seek bar container '
        'above the button bar', () {
      // Button bar extent 56 + 8 of margins, the bar
      // translated 16 down over it, the container 48.
      expect(
        desktopChannelStripBottomClearance(
          columnPaddingBottom: 0,
          seekBarMarginBottom: 0,
          seekBarContainerHeight: 48,
          buttonBarExtent: 64,
          seekBarTranslate: 16,
        ),
        64 - 16 + 48 + channelStripControlsGap,
      );
    });
  });

  group('channelStripScrollOffsetFor', () {
    test('the first card needs no scrolling', () {
      expect(
        channelStripScrollOffsetFor(index: 0, maxScrollExtent: 500),
        0,
      );
    });

    test('a card scrolls by the strides ahead of it', () {
      expect(
        channelStripScrollOffsetFor(index: 3, maxScrollExtent: 2000),
        3 * (channelStripCardWidth + channelStripCardSpacing),
      );
    });

    test('the offset clamps at the end of the row', () {
      expect(
        channelStripScrollOffsetFor(index: 30, maxScrollExtent: 500),
        500,
      );
    });

    test('a row that fits needs no scrolling', () {
      expect(channelStripScrollOffsetFor(index: 4, maxScrollExtent: 0), 0);
    });
  });
}
