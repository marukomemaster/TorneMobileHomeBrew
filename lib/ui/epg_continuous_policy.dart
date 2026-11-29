/// The programme guide's continuous, multi-day grid
/// (owner request 2026-11-29: scrolling down past the
/// end of a day should run straight into the next day,
/// the way the official torne mobile's guide does,
/// instead of stopping at a day tab).
///
/// The grid lays every day it holds out in one column
/// of time: day d occupies minutes [d × 1440, (d + 1) ×
/// 1440) of one span that starts at the first day's
/// JST midnight. A programme that crosses midnight is
/// one tile crossing the boundary, never two clipped
/// halves. These are the span's pure conversions — the
/// day a scroll offset shows, the offset a day starts
/// at, a programme's place in the span, and the window
/// of the span worth building tiles for (eight days of
/// tiles is far more than any viewport shows, so the
/// grid builds only the window around the scroll
/// offset; see the grid in epg_screen.dart).
library;

/// Broadcast minutes in one guide day.
const int epgDayMinutes = 24 * 60;

/// A programme's place in the continuous span, in
/// minutes from the span's start ([rangeStart], the
/// first day's JST midnight), clamped to the span:
/// a programme that starts before the span (the guide
/// range can open mid-programme) starts at 0, and one
/// that ends after it ends at [totalMinutes]. The
/// judgement is in whole minutes, the grid's own
/// grain (the tiles have always been placed by
/// difference.inMinutes).
({int startMinute, int endMinute}) epgEventSpanInRange({
  required DateTime rangeStart,
  required int totalMinutes,
  required DateTime start,
  required DateTime end,
}) {
  final startMinute = start.difference(rangeStart).inMinutes;
  final endMinute = end.difference(rangeStart).inMinutes;
  return (
    startMinute: startMinute < 0 ? 0 : startMinute,
    endMinute: endMinute > totalMinutes ? totalMinutes : endMinute,
  );
}

/// Whether a span of minutes intersects a window of
/// minutes: the culling test for one tile. Touching
/// edges do not intersect — a programme that ends
/// exactly where the window opens shows nothing in it.
bool epgSpanIntersectsWindow({
  required int spanStart,
  required int spanEnd,
  required double windowStart,
  required double windowEnd,
}) => spanEnd > windowStart && spanStart < windowEnd;

/// The window of the span (in minutes) worth building
/// tiles for: the visible minutes for a scroll offset
/// of [scrollOffsetPx] over a viewport [viewportPx]
/// tall at [pxPerMinute], widened by [bufferMinutes]
/// on both sides so a scroll in flight does not run
/// into unbuilt space, and clamped to the span
/// [0, totalMinutes].
({double startMinute, double endMinute}) epgCullWindow({
  required double scrollOffsetPx,
  required double viewportPx,
  required double pxPerMinute,
  required double bufferMinutes,
  required int totalMinutes,
}) {
  if (pxPerMinute <= 0) {
    return (startMinute: 0, endMinute: totalMinutes.toDouble());
  }
  final first = scrollOffsetPx / pxPerMinute - bufferMinutes;
  final last = (scrollOffsetPx + viewportPx) / pxPerMinute + bufferMinutes;
  return (
    startMinute: first < 0 ? 0 : first,
    endMinute: last > totalMinutes ? totalMinutes.toDouble() : last,
  );
}

/// The index of the day at the top of the viewport for
/// a scroll offset of [scrollOffsetPx] at
/// [pxPerMinute], held inside the [dayCount] days the
/// span holds: the day the day selector highlights
/// while the viewer scrolls across the boundaries.
int epgVisibleDayIndex({
  required double scrollOffsetPx,
  required double pxPerMinute,
  required int dayCount,
}) {
  if (pxPerMinute <= 0 || dayCount <= 0) return 0;
  final minute = scrollOffsetPx / pxPerMinute;
  final index = minute ~/ epgDayMinutes;
  if (index < 0) return 0;
  if (index >= dayCount) return dayCount - 1;
  return index;
}

/// The scroll offset (pixels) a day starts at: where
/// the day selector's jump lands for [dayIndex].
double epgDayStartOffsetPx({
  required int dayIndex,
  required double pxPerMinute,
}) => dayIndex * epgDayMinutes * pxPerMinute;
