/// The torne-style reskin (owner request 2026-12-01, stage 1):
/// the standard Android edition's look moves towards the
/// official torne mobile app's — a light grey gradient behind
/// white rounded cards, and a home launcher of large glossy
/// round buttons in the official app's button colours.
///
/// Scope, decided with the owner: Android standard edition
/// only. The TV edition and the desktop builds keep the
/// existing look exactly, as does iOS. Only the layout and
/// the colours are borrowed: no Sony / torne logos, names or
/// mascot artwork are used anywhere — the button glyphs are
/// Material icons and the labels are this app's own.
///
/// The gate is a pure function of two facts so it can be
/// pinned by unit tests; the provider below is the one place
/// that reads the facts (the app variant and the platform).
library;

import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/variant.dart';

/// Whether the torne-style look applies: the Android build
/// of the standard edition, and nothing else. The TV edition
/// is an Android build too, so the variant half of the gate
/// is what keeps Fire TV on the existing look; the platform
/// half keeps the desktops and iOS on it.
bool useTorneStyle({required bool isTvVariant, required bool isAndroid}) =>
    isAndroid && !isTvVariant;

/// The torne reservation row's text shape (owner request
/// 2026-12-01, real-device feedback): the title is held to
/// two lines and the channel / date / span line to two,
/// and each slot reserves the full two lines even when its
/// text is shorter, so every card in the list stands the
/// same height — the uniformity the recorded-titles list
/// already has, carried to the reservations. A title that
/// needs more room is cut with an ellipsis; the owner
/// accepted the cut in exchange for the fixed height.
const int torneScheduleTitleLines = 2;
const int torneScheduleSubtitleLines = 2;

/// The channel number's torne-style label (owner request
/// 2026-12-02): the value is the channel list's own
/// `channelNumber` — the recorded-titles and reservation
/// rows' source, so one channel reads as the same number
/// on every screen — padded to the three digits the
/// official app shows (031 / 101 / 218). Numbers already
/// three digits or longer pass through untouched.
String torneChannelNumberText(int channelNumber) =>
    channelNumber.toString().padLeft(3, '0');

/// The home launcher buttons' diameters (owner report
/// 2026-12-02, from the owner's own side-by-side photos
/// of this app's home and the official app's home on the
/// same phone): the first build's buttons measured about
/// 250/1000 of the screen width against the official
/// app's 192/1000 (ratio 0.77), and the small buttons
/// 158 against 136 (ratio 0.86). So the big buttons come
/// down from 88 to 68 and the small ones from 56 to 48
/// (see _TorneLauncher in home_screen.dart).
const double torneHomeBigButtonSize = 68;
const double torneHomeSmallButtonSize = 48;

/// The gap between two big launcher entries, and with it
/// the big column's height: five buttons and four gaps.
/// The small column (three 48s and two 22s) is shorter,
/// so the big column sets the launcher group's height.
const double torneHomeBigEntryGap = 16;
const double torneHomeLauncherGroupHeight =
    5 * torneHomeBigButtonSize + 4 * torneHomeBigEntryGap;

/// How the home's spare height is shared around the
/// launcher group (owner report 2026-12-02: with the
/// group anchored to the bottom, the whole spare height
/// collected as one void between the Korosuke bubble and
/// the buttons and the balance read badly). The spare
/// space is split above and below the group in this
/// ratio instead, so the group floats in the lower
/// middle of the screen — still thumb-near, but with
/// breathing room under it too, and no single void
/// anywhere on the home.
const int torneHomeSpaceAboveWeight = 5;
const int torneHomeSpaceBelowWeight = 4;

/// The torne-style look is in force in this process. Tests
/// override this provider to pin either side of the gate
/// without faking the platform.
final torneStyleProvider = Provider<bool>((ref) {
  final variant = ref.watch(appVariantProvider);
  return useTorneStyle(isTvVariant: variant.isTv, isAndroid: Platform.isAndroid);
});

/// The reskin's colours, sampled from the official app's
/// screens the owner photographed (2026-12-01): the home
/// buttons' hues (blue / orange / purple / olive / pink), the
/// pale grey backdrop, the white cards. Values are this app's
/// own approximations of those hues, not extracted assets.
abstract final class TornePalette {
  /// Backdrop gradient, top: near-white grey.
  static const Color backgroundTop = Color(0xFFF8F9FA);

  /// Backdrop gradient, bottom: the pale blue-grey the
  /// official screens settle into.
  static const Color backgroundBottom = Color(0xFFDCE2E7);

  /// Flat backdrop colour (the theme's scaffold colour; the
  /// launcher and the card lists paint the gradient over it).
  static const Color background = Color(0xFFE9EDEF);

  /// Card outline on the backdrop.
  static const Color cardBorder = Color(0xFFD3DADE);

  /// Dark slate of the HDD chip and the label text.
  static const Color slate = Color(0xFF37474F);

  /// Secondary label grey.
  static const Color labelGrey = Color(0xFF78909C);

  // The five home buttons, lightest tint to deepest shade.
  static const List<Color> tvBlue = [
    Color(0xFF7ED3FC),
    Color(0xFF29ABE2),
    Color(0xFF0288D1),
  ];
  static const List<Color> videoOrange = [
    Color(0xFFFFE082),
    Color(0xFFFFB300),
    Color(0xFFFB8C00),
  ];
  static const List<Color> guidePurple = [
    Color(0xFFCE93D8),
    Color(0xFFAB47BC),
    Color(0xFF7B1FA2),
  ];
  static const List<Color> searchOlive = [
    Color(0xFFDCE775),
    Color(0xFFAFB42B),
    Color(0xFF827717),
  ];
  static const List<Color> rankingPink = [
    Color(0xFFFCE4EC),
    Color(0xFFF48FB1),
    Color(0xFFEC407A),
  ];

  // The smaller side buttons.
  static const List<Color> scheduleRed = [
    Color(0xFFEF9A9A),
    Color(0xFFE53935),
    Color(0xFFB71C1C),
  ];
  static const List<Color> autoRecordTeal = [
    Color(0xFF80CBC4),
    Color(0xFF26A69A),
    Color(0xFF00695C),
  ];
  static const List<Color> settingsGreen = [
    Color(0xFFC5E1A5),
    Color(0xFF8BC34A),
    Color(0xFF558B2F),
  ];
}

/// The backdrop gradient of the torne-style screens: pale at
/// the top, settling into blue-grey at the bottom.
const LinearGradient torneBackgroundGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [TornePalette.backgroundTop, TornePalette.backgroundBottom],
);

/// Wraps [child] in the torne backdrop gradient. Used by the
/// screens the reskin covers; a no-op layering cost elsewhere
/// is avoided by only building it when the style is in force
/// (the callers gate on [torneStyleProvider]).
class TorneBackdrop extends StatelessWidget {
  const TorneBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: torneBackgroundGradient),
      child: child,
    );
  }
}

/// The theme the standard Android edition runs with when the
/// reskin is in force. The app ships a single light theme
/// today (no dark variant, no theme-mode setting), so this
/// replaces that one theme on the gated builds only: a pale
/// backdrop, white rounded cards, and the torne blue as the
/// seed the component colours derive from. Every other build
/// keeps the indigo theme it has always had (see main.dart).
ThemeData buildTorneTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: TornePalette.tvBlue[1],
    brightness: Brightness.light,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: TornePalette.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: TornePalette.backgroundTop,
      foregroundColor: TornePalette.slate,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: TornePalette.cardBorder),
      ),
    ),
  );
}
