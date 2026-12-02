/// The startup screen setting (owner request,
/// 2026-12-02): which of the app shell's tabs a cold
/// start opens on — a setting modelled on the startup
/// screen choice of another app the owner uses.
///
/// The choice is one of the shell's content tabs: home
/// (the standard start), live viewing, schedules,
/// recorded titles, the programme guide. The settings
/// tab is deliberately not a choice — it is where the
/// choice itself lives, not a screen a start opens on.
///
/// ## Storage and fallback
///
/// The stored form is the value's [Enum.name] under
/// [startupScreenStorageKey]. Nothing stored, and any
/// name this build does not know — a newer build's
/// choice, or corruption — read as
/// [StartupScreen.home], so a viewer who never opens
/// the setting gets exactly the start this app has
/// always had.
///
/// ## How the choice reaches the first tab
///
/// The shell's tab notifier (app/state.dart) starts
/// from the home tab, as it always has, reads the
/// store once as it builds, and applies the stored tab
/// when the read lands — unless the viewer has already
/// picked a tab in this session, whose pick stands
/// (the read is asynchronous; a late landing must not
/// yank a tab from under the viewer). Changing the
/// setting does not move the current tab: it takes
/// effect from the next launch, which the settings row
/// says.
///
/// Nothing else competes for the first tab. The TV
/// edition's cast receiver — the one external source
/// of navigation — pushes its player as a route above
/// the shell and never routes through the tab index,
/// so a cast launch held for the next resume
/// (resident mode) is unaffected by the choice. The
/// TV edition runs the same shell, so the choice
/// applies there too, and its startup flow (the
/// resident service restore) does not involve the tab.
library;

/// The key-value store key the startup screen choice
/// is kept under (see the library comment for the
/// stored form and its fallback).
const String startupScreenStorageKey = 'startup_screen';

/// A screen the app can open on at a cold start. The
/// stored form is the value's [name].
enum StartupScreen {
  home(tabIndex: 0, label: 'ホーム（標準）'),
  live(tabIndex: 1, label: 'TV視聴'),
  schedules(tabIndex: 2, label: '予約'),
  titles(tabIndex: 3, label: '録画済み'),
  epg(tabIndex: 4, label: '番組表');

  const StartupScreen({required this.tabIndex, required this.label});

  /// The app shell tab this choice opens. The values
  /// are the shell's tab indices (AppTabs in
  /// app/state.dart); the correspondence is pinned by
  /// test/startup_screen_policy_test.dart, so a future
  /// tab insertion cannot silently re-point a stored
  /// choice at a different screen.
  final int tabIndex;

  /// The label the settings row and the picker show.
  final String label;
}

/// Parses the stored form of the startup screen
/// choice. Null, and any name this build does not
/// know, read as [StartupScreen.home] — the start this
/// app has always had (see the library comment).
StartupScreen parseStartupScreen(String? raw) {
  for (final screen in StartupScreen.values) {
    if (screen.name == raw) return screen;
  }
  return StartupScreen.home;
}

/// The shell tab index a stored value opens on: the
/// parse and the mapping in one step, for the tab
/// notifier's startup read.
int startupTabIndexFor(String? raw) => parseStartupScreen(raw).tabIndex;
