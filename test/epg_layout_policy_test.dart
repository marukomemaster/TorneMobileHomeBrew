import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/ui/epg_layout_policy.dart';

void main() {
  group('epgChannelColumnWidth', () {
    test('an unmeasured width reads as the standard width', () {
      expect(epgChannelColumnWidth(gridWidth: 0), epgStandardChannelWidth);
      expect(epgChannelColumnWidth(gridWidth: -10), epgStandardChannelWidth);
    });

    test('a wide viewport keeps the standard width', () {
      expect(epgChannelColumnWidth(gridWidth: 1200), epgStandardChannelWidth);
      expect(epgChannelColumnWidth(gridWidth: 800), epgStandardChannelWidth);
      // Exactly three standard columns fit: still the standard width.
      expect(
        epgChannelColumnWidth(gridWidth: 3 * epgStandardChannelWidth),
        epgStandardChannelWidth,
      );
    });

    test('a narrow viewport divides into three columns', () {
      // A phone's grid area (390 across less the ruler): three
      // columns of a third each, not two standard ones and a
      // sliver.
      expect(epgChannelColumnWidth(gridWidth: 348), 116);
      expect(epgChannelColumnWidth(gridWidth: 389), closeTo(389 / 3, 1e-9));
      // Just under three standard columns: still thirds.
      expect(
        epgChannelColumnWidth(gridWidth: 3 * epgStandardChannelWidth - 1),
        closeTo((3 * epgStandardChannelWidth - 1) / 3, 1e-9),
      );
    });
  });
}
