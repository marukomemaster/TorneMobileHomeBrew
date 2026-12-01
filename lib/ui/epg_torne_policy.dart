/// The torne-style programme guide (owner request
/// 2026-12-01, stage 2): the two pieces of the official
/// guide's look this stage borrows — the rainbow time
/// ruler down the left edge, and pastel genre tiles.
///
/// Scope is the same as the rest of the reskin
/// (torne_style_policy.dart): the standard Android
/// edition. Where the classic guide blends a saturated
/// genre colour over the theme surface (epg_genre.dart),
/// the torne tiles paint a pastel of the genre's kind
/// directly — the official guide's impression, with the
/// mapping the owner pointed at (drama pale blue, news
/// near-white, anime pink). Text stays the theme's dark
/// on-surface over every pastel, so contrast is kept.
///
/// The on-air reading does not change hands: an on-air
/// torne tile deepens its pastel by blending the
/// saturated genre colour over it, and the frame
/// priority (reserved red over on-air accent) stays
/// epg_onair_policy's epgTileFrame, untouched.
library;

import 'package:material_ui/material_ui.dart';

import 'epg_genre.dart';
import 'epg_onair_policy.dart';
import 'torne_style_policy.dart';

/// The ruler colour of one hour of the day: the rainbow
/// band runs the hue wheel once around the clock — 15°
/// per hour — at a pastel lightness, so the hour numeral
/// over it (see [epgRulerHourTextColor]) stays readable
/// on every segment.
Color epgRulerHourColor(int hour) {
  final h = (hour % 24 + 24) % 24;
  return HSLColor.fromAHSL(1, h * 15.0, 0.65, 0.74).toColor();
}

/// The hour numerals over the rainbow band: the theme
/// slate the launcher's labels use — dark enough for
/// every pastel segment of the band.
const Color epgRulerHourTextColor = TornePalette.slate;

/// The torne tile's pastel for an ARIB genre level-1
/// value, or null when the genre has no colour (the
/// reserved / extension ranges, no genre): the caller
/// falls back to the colour un-genred tiles have always
/// had, exactly as epgGenreTileColor does.
Color? epgTorneGenreColor(int? genreLevel1) => switch (genreLevel1) {
  0 => const Color(0xFFEFF3F7), // ニュース・報道: near-white grey
  1 => const Color(0xFFDFF3E2), // スポーツ: pale green
  2 => const Color(0xFFDFF5F1), // 情報・ワイドショー: pale teal
  3 => const Color(0xFFD6EBFF), // ドラマ: pale blue
  4 => const Color(0xFFEBDFF7), // 音楽: pale purple
  5 => const Color(0xFFFFEFC4), // バラエティ: pale amber
  6 => const Color(0xFFDCDCF5), // 映画: pale indigo
  7 => const Color(0xFFFFDCE8), // アニメ・特撮: pink
  8 => const Color(0xFFF0E2D0), // ドキュメンタリー・教養: pale tan
  9 => const Color(0xFFDEE7EC), // 劇場・公演: pale blue grey
  10 => const Color(0xFFF5EBC8), // 趣味・教育: pale gold
  11 => const Color(0xFFE4DCF5), // 福祉: pale violet
  15 => const Color(0xFFEDEDED), // その他: light grey
  _ => null,
};

/// The background colour of a resting torne tile: its
/// genre's pastel, or [fallback] when the genre has no
/// colour — the same fallback the classic tile keeps.
Color epgTorneGenreTileColor({
  required int? genreLevel1,
  required Color fallback,
}) {
  return epgTorneGenreColor(genreLevel1) ?? fallback;
}

/// How strongly the saturated genre colour deepens an
/// on-air torne tile's pastel: the resting pastel says
/// the kind; this blend over it says it is on now,
/// mirroring epgOnAirTintStrength's step over the
/// resting tint in the classic guide.
const double epgTorneOnAirBlendStrength = 0.38;

/// The background colour of an on-air torne tile: the
/// genre's saturated colour (epgGenreColor) blended at
/// [epgTorneOnAirBlendStrength] over its pastel. A genre
/// without a colour blends [accent] at the classic
/// on-air accent strength over [fallback] instead — the
/// same escape epgOnAirTileColor takes.
Color epgTorneOnAirTileColor({
  required int? genreLevel1,
  required Color fallback,
  required Color accent,
}) {
  final pastel = epgTorneGenreColor(genreLevel1);
  final base = epgGenreColor(genreLevel1);
  if (pastel != null && base != null) {
    return Color.alphaBlend(
      base.withAlpha((epgTorneOnAirBlendStrength * 255).round()),
      pastel,
    );
  }
  return Color.alphaBlend(
    accent.withAlpha((epgOnAirAccentTintStrength * 255).round()),
    fallback,
  );
}
