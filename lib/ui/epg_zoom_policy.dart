/// The programme guide's vertical zoom (owner request
/// 2026-11-28: the official app's guide pinches in and
/// out — this is the same gesture, over the same scale).
///
/// The grid's density is pixels per broadcast minute; at
/// scale 1 the density is [epgBasePxPerMinute], the
/// density the guide has always had. The scale is
/// clamped to [epgMinZoomScale]–[epgMaxZoomScale]: below
/// the bottom, a day shrinks until no tile can carry a
/// title; above the top, one programme fills the screen
/// and the day stops being an overview. Pure conversions
/// only — the grid, the persisted setting and the tests
/// all read the scale through here.
///
/// The untouched guide's default (owner request
/// 2026-11-29): on a phone in portrait the official
/// guide shows some fifteen hours at a glance, so until
/// the viewer pinches (nothing stored), a narrow
/// viewport starts at the scale that frames
/// [epgTargetVisibleMinutes] — see
/// [epgDefaultScaleForViewport]. A wide viewport (a
/// tablet, a desktop window, a TV) keeps the scale the
/// guide has always started at. A stored scale — the
/// viewer's own pinch — always wins over the default.
library;

/// Pixels per broadcast minute at zoom scale 1.
const double epgBasePxPerMinute = 2.4;

/// The smallest zoom scale (the day at its densest).
/// 0.25 puts the density at 0.6 px/min, the floor the
/// fifteen-hour framing asks for on a phone; it was
/// 0.5 until 2026-11-29, when the denser default made
/// the bottom of the range reachable.
const double epgMinZoomScale = 0.25;

/// The largest zoom scale (the day at its roomiest).
const double epgMaxZoomScale = 3.0;

/// The scale an untouched guide sits at on a wide
/// viewport — and the fallback every unparseable or
/// missing stored value reads as.
const double epgDefaultZoomScale = 1.0;

/// How much broadcast time an untouched narrow guide
/// frames at once: the official app's phone guide
/// shows about fifteen hours.
const int epgTargetVisibleMinutes = 15 * 60;

/// The grid width at and above which a viewport counts
/// as wide: its untouched default stays
/// [epgDefaultZoomScale], whatever its height.
const double epgWideViewportMinWidth = 600;

/// [scale] held inside the zoom range.
double clampEpgZoomScale(double scale) =>
    scale.clamp(epgMinZoomScale, epgMaxZoomScale);

/// The grid density for [scale]: pixels per broadcast
/// minute, the scale clamped first.
double epgPxPerMinuteForScale(double scale) =>
    epgBasePxPerMinute * clampEpgZoomScale(scale);

/// The persisted scale's read (the key-value store holds
/// it as a plain double literal): anything unparseable
/// is the default scale, never an error — a broken stored
/// value must not break the guide.
double decodeEpgZoomScale(String? raw) {
  final value = raw == null ? null : double.tryParse(raw);
  return value == null ? epgDefaultZoomScale : clampEpgZoomScale(value);
}

/// The zoom setting as the provider carries it: the
/// scale, and whether it is the viewer's own — read
/// back from the store, or set by a pinch. The
/// distinction is what lets an untouched guide open
/// at the viewport's default (see
/// [epgDefaultScaleForViewport]) while a stored scale
/// wins the moment it lands.
class EpgZoomSetting {
  const EpgZoomSetting({required this.scale, required this.isStored});

  /// The stored scale, or [epgDefaultZoomScale] while
  /// nothing is stored.
  final double scale;

  /// Whether [scale] is the viewer's own: stored in
  /// the key-value store, or set by a pinch this
  /// session.
  final bool isStored;
}

/// The scale an untouched guide (nothing stored) opens
/// at over a grid viewport [gridWidth] × [gridHeight]:
/// on a narrow viewport, the scale that frames
/// [epgTargetVisibleMinutes] — clamped into the zoom
/// range and never above [epgDefaultZoomScale], so a
/// tall phone keeps at most the classic density; on a
/// wide viewport, and before the viewport has been
/// measured, [epgDefaultZoomScale] itself.
double epgDefaultScaleForViewport({
  required double gridWidth,
  required double gridHeight,
}) {
  if (gridWidth <= 0 || gridHeight <= 0) return epgDefaultZoomScale;
  if (gridWidth >= epgWideViewportMinWidth) return epgDefaultZoomScale;
  final needed = (gridHeight / epgTargetVisibleMinutes) / epgBasePxPerMinute;
  return needed.clamp(epgMinZoomScale, epgDefaultZoomScale);
}
