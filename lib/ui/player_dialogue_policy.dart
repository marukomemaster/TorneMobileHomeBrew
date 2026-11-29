/// The dialogue enhancement (owner request, 2026-11-30):
/// an optional audio filter that lifts quiet passages —
/// dialogue above all — toward the loud ones, so speech
/// stops drowning under the music.
///
/// The failure it answers: in movies on the Windows build
/// (owner report, 2026-11-30), the background music comes
/// through clearly while the dialogue is barely audible.
/// The assumed shape — a guess, marked as such; the
/// streams were not measured — is a 5.1-channel source
/// downmixed to stereo, which leaves the centre channel
/// (where dialogue lives) low against the front pair.
/// The affected titles carry a single audio track, so
/// there is no main/sub audio switch to escape to, and
/// the volume boost (see player_volume_policy.dart)
/// cannot help either: it raises everything together and
/// leaves the dialogue-to-music ratio exactly where it
/// was.
///
/// The filter is mpv's `dynaudnorm` (dynamic audio
/// normalization): it tracks the programme's level over
/// a short window and applies a time-varying gain that
/// raises quiet passages toward the peak level, bounded
/// by a maximum gain. Loud passages pass through
/// untouched — the filter only ever turns quiet parts
/// up, never loud parts down — so the balance shifts
/// toward the dialogue without re-mixing the channels.
///
/// The parameters ([mpvDialogueEnhanceFilter]):
///
///  * `f=250` — the analysis frame is 250 ms, half the
///    filter's 500 ms default. A shorter frame follows
///    dialogue-sized phrases instead of averaging each
///    estimate over a span that mixes speech and music
///    together.
///  * `g=15` — the gain smoothing window is 15 frames
///    (the default is 31). The smoothed span shrinks in
///    proportion to the frame — about 3.75 s in place of
///    about 15.5 s — so the gain settles within a scene
///    instead of bleeding across scene changes.
///  * The peak target (0.95) and the maximum gain (10)
///    keep the filter's defaults. The gain cap is the
///    restraint: a quiet passage can be lifted at most
///    tenfold, which bounds how hard the music's own
///    quiet moments are pumped up alongside the speech.
///
/// The choice is offered on the same platforms as the
/// volume boost (Android and the desktop builds; see
/// [showsDialogueEnhanceSetting]): the platforms whose
/// playback this app steers through mpv directly. iOS
/// stays without it — unmeasured there, and outside the
/// scope of the report this answers.
///
/// Whether the filter makes a given title's dialogue
/// audible can only be judged by ear on a real device;
/// nothing here claims a measured result.
library;

/// The `af` value the player sets before open while the
/// dialogue enhancement is on: mpv's dynaudnorm with the
/// frame and smoothing chosen for dialogue (see the
/// library comment for the reasoning). Written only when
/// the setting is on, so the off path leaves mpv's audio
/// chain exactly as it was.
const String mpvDialogueEnhanceFilter = 'dynaudnorm=f=250:g=15';

/// The `af` value to set before open, or null to set
/// nothing: only an enabled enhancement writes the
/// property, so a playback with the setting off keeps
/// the audio chain exactly as it was before this setting
/// existed. The filter is independent of the volume
/// boost — `af` and `volume` are separate properties —
/// so the two combine freely.
String? mpvAudioFilterPropertyFor(bool enabled) =>
    enabled ? mpvDialogueEnhanceFilter : null;

/// Whether the settings screen offers the dialogue
/// enhancement on the running platform: Android and the
/// desktop platforms (Windows / macOS / Linux) show it;
/// iOS does not (see the library comment for the
/// reasoning). The platform flags are passed in rather
/// than read here, so the gate stays a pure, testable
/// decision — the same gate as the volume boost's
/// (showsVolumeBoostSetting in player_volume_policy.dart).
bool showsDialogueEnhanceSetting({
  required bool isAndroid,
  required bool isMacOS,
  required bool isLinux,
  required bool isWindows,
}) => isAndroid || isMacOS || isLinux || isWindows;
