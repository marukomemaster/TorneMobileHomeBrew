/// How wide one channel column of the programme guide
/// is, decided from the width the grid actually gets
/// (owner request 2026-11-29: the official torne
/// mobile's guide shows three channel columns across a
/// phone in portrait, and the viewer asked for the same
/// density here).
///
/// The grid has always laid its columns out at
/// [epgStandardChannelWidth]; on a wide viewport (a
/// tablet, a desktop window, a TV) that stays exactly
/// as it was. A narrow viewport cannot fit three
/// standard columns, so below the width three of them
/// need, the columns divide the viewport into three
/// instead — three narrower columns over two standard
/// ones and a sliver of a third. Pure arithmetic only:
/// the grid, the channel snap physics and the tests all
/// read the width through here.
library;

/// The channel column width the guide has always had,
/// and the width every wide viewport still gets.
const double epgStandardChannelWidth = 172;

/// How many channel columns a narrow viewport shows.
const int epgNarrowVisibleColumns = 3;

/// The column width for a grid viewport [gridWidth]
/// wide: the standard width once three standard
/// columns fit, a third of the viewport below that.
/// A width that has not been measured yet (zero or
/// negative, before the first layout) reads as the
/// standard width.
double epgChannelColumnWidth({required double gridWidth}) {
  if (gridWidth <= 0) return epgStandardChannelWidth;
  final threeStandard = epgStandardChannelWidth * epgNarrowVisibleColumns;
  if (gridWidth < threeStandard) return gridWidth / epgNarrowVisibleColumns;
  return epgStandardChannelWidth;
}
