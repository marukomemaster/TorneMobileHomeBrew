import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/ui/epg_continuous_policy.dart';

void main() {
  // The span opens at 2026-11-29 00:00 JST (2026-11-28 15:00 UTC)
  // and holds two days.
  final rangeStart = DateTime.utc(2026, 11, 28, 15);
  const totalMinutes = 2 * epgDayMinutes;

  DateTime jst(int day, int hour, [int minute = 0]) =>
      DateTime.utc(2026, 11, day, hour, minute).subtract(
        const Duration(hours: 9),
      );

  group('epgEventSpanInRange', () {
    test('a programme inside the span sits at its minutes', () {
      final span = epgEventSpanInRange(
        rangeStart: rangeStart,
        totalMinutes: totalMinutes,
        start: jst(29, 10),
        end: jst(29, 10, 30),
      );
      expect(span.startMinute, 600);
      expect(span.endMinute, 630);
    });

    test('a programme crossing midnight is one span across the boundary', () {
      final span = epgEventSpanInRange(
        rangeStart: rangeStart,
        totalMinutes: totalMinutes,
        start: jst(29, 23, 30),
        end: jst(30, 0, 30),
      );
      expect(span.startMinute, epgDayMinutes - 30);
      expect(span.endMinute, epgDayMinutes + 30);
    });

    test('a programme that started before the span starts at 0', () {
      final span = epgEventSpanInRange(
        rangeStart: rangeStart,
        totalMinutes: totalMinutes,
        start: jst(28, 23),
        end: jst(29, 0, 30),
      );
      expect(span.startMinute, 0);
      expect(span.endMinute, 30);
    });

    test('a programme that ends after the span ends at its end', () {
      final span = epgEventSpanInRange(
        rangeStart: rangeStart,
        totalMinutes: totalMinutes,
        start: jst(30, 23, 30),
        end: jst(31, 1),
      );
      expect(span.startMinute, totalMinutes - 30);
      expect(span.endMinute, totalMinutes);
    });
  });

  group('epgSpanIntersectsWindow', () {
    test('an overlapping span intersects', () {
      expect(
        epgSpanIntersectsWindow(
          spanStart: 100,
          spanEnd: 200,
          windowStart: 150,
          windowEnd: 300,
        ),
        isTrue,
      );
      expect(
        epgSpanIntersectsWindow(
          spanStart: 100,
          spanEnd: 200,
          windowStart: 0,
          windowEnd: 150,
        ),
        isTrue,
      );
    });

    test('touching edges do not intersect', () {
      expect(
        epgSpanIntersectsWindow(
          spanStart: 100,
          spanEnd: 200,
          windowStart: 200,
          windowEnd: 300,
        ),
        isFalse,
      );
      expect(
        epgSpanIntersectsWindow(
          spanStart: 100,
          spanEnd: 200,
          windowStart: 0,
          windowEnd: 100,
        ),
        isFalse,
      );
    });

    test('a span outside the window does not intersect', () {
      expect(
        epgSpanIntersectsWindow(
          spanStart: 500,
          spanEnd: 600,
          windowStart: 0,
          windowEnd: 300,
        ),
        isFalse,
      );
    });
  });

  group('epgCullWindow', () {
    test('at the top the window opens at 0 and runs past the viewport', () {
      final window = epgCullWindow(
        scrollOffsetPx: 0,
        viewportPx: 600,
        pxPerMinute: 2.4,
        bufferMinutes: 250,
        totalMinutes: totalMinutes,
      );
      expect(window.startMinute, 0);
      expect(window.endMinute, closeTo(250 + 250, 1e-9));
    });

    test('mid-span the window brackets the visible minutes', () {
      final window = epgCullWindow(
        scrollOffsetPx: epgDayMinutes * 2.4,
        viewportPx: 600,
        pxPerMinute: 2.4,
        bufferMinutes: 250,
        totalMinutes: totalMinutes,
      );
      expect(window.startMinute, closeTo(epgDayMinutes - 250, 1e-9));
      expect(window.endMinute, closeTo(epgDayMinutes + 250 + 250, 1e-9));
    });

    test('at the end the window closes at the span end', () {
      final window = epgCullWindow(
        scrollOffsetPx: totalMinutes * 2.4,
        viewportPx: 600,
        pxPerMinute: 2.4,
        bufferMinutes: 250,
        totalMinutes: totalMinutes,
      );
      expect(window.endMinute, totalMinutes.toDouble());
    });

    test('a broken density reads as the whole span', () {
      final window = epgCullWindow(
        scrollOffsetPx: 100,
        viewportPx: 600,
        pxPerMinute: 0,
        bufferMinutes: 250,
        totalMinutes: totalMinutes,
      );
      expect(window.startMinute, 0);
      expect(window.endMinute, totalMinutes.toDouble());
    });
  });

  group('epgVisibleDayIndex', () {
    test('the day at the top of the viewport', () {
      expect(
        epgVisibleDayIndex(
          scrollOffsetPx: 0,
          pxPerMinute: 2.4,
          dayCount: 2,
        ),
        0,
      );
      expect(
        epgVisibleDayIndex(
          scrollOffsetPx: (epgDayMinutes - 1) * 2.4,
          pxPerMinute: 2.4,
          dayCount: 2,
        ),
        0,
      );
      expect(
        epgVisibleDayIndex(
          scrollOffsetPx: epgDayMinutes * 2.4,
          pxPerMinute: 2.4,
          dayCount: 2,
        ),
        1,
      );
    });

    test('the index is held inside the span', () {
      expect(
        epgVisibleDayIndex(
          scrollOffsetPx: 100 * epgDayMinutes * 2.4,
          pxPerMinute: 2.4,
          dayCount: 2,
        ),
        1,
      );
      expect(
        epgVisibleDayIndex(
          scrollOffsetPx: -50,
          pxPerMinute: 2.4,
          dayCount: 2,
        ),
        0,
      );
    });
  });

  group('epgDayStartOffsetPx', () {
    test('a day starts at its minutes times the density', () {
      expect(epgDayStartOffsetPx(dayIndex: 0, pxPerMinute: 2.4), 0);
      expect(
        epgDayStartOffsetPx(dayIndex: 2, pxPerMinute: 2.4),
        closeTo(2 * epgDayMinutes * 2.4, 1e-9),
      );
      expect(
        epgDayStartOffsetPx(dayIndex: 1, pxPerMinute: 0.6),
        closeTo(epgDayMinutes * 0.6, 1e-9),
      );
    });
  });
}
