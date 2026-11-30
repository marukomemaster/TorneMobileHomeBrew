/// The dialogue enhancement (owner request, 2026-11-30):
/// an optional audio filter that tilts the sound toward
/// the speech band, so dialogue stops drowning under
/// the music.
///
/// The failure it answers: in movies on the Windows
/// build (owner report, 2026-11-30), the background
/// music comes through clearly while the dialogue is
/// barely audible. The assumed shape — a guess, marked
/// as such; the streams were not measured — is a
/// 5.1-channel source downmixed to stereo, which leaves
/// the centre channel (where dialogue lives) low
/// against the front pair. The affected titles carry a
/// single audio track, so there is no main/sub audio
/// switch to escape to, and the volume boost (see
/// player_volume_policy.dart) cannot help either: it
/// raises everything together and leaves the
/// dialogue-to-music ratio exactly where it was.
///
/// ## The filter: why an equalizer chain, not dynaudnorm
///
/// The first version of this setting pinned mpv's
/// `dynaudnorm` (dynamic audio normalization). On the
/// owner's Windows machine that build failed to start
/// at all (measured, 2026-11-30): the start error read
/// "Option af: 'dynaudnorm' isn't supported." The
/// bundled libmpv builds are custom (see
/// tool/libmpv/README.md), and their FFmpeg component
/// selection explains it — every selective build
/// disables all libavfilter filters and re-enables
/// exactly two:
///
///  * Windows (FFmpeg n7.1.5, mpv v0.39.0;
///    media-kit/libmpv-win32-video-cmake superbuild):
///    `--disable-filters`, then only
///    `--enable-filter=overlay` and
///    `--enable-filter=equalizer`.
///  * Android (FFmpeg 6.0; media-kit/
///    libmpv-android-video-build commit 1ecf510,
///    flavors/default.sh): `--disable-filters`, then
///    only `overlay` and `equalizer`.
///  * Darwin — iOS / macOS (FFmpeg 6.0; media-kit/
///    libmpv-darwin-build commit aadae8c, mk-pkg-ffmpeg
///    meson options): `--disable-all`, with filters
///    again only `overlay` and `equalizer`.
///
/// `dynaudnorm` and `loudnorm` — the normalization
/// filters — are in none of them, so neither can be
/// used. (The Linux build is the exception: its FFmpeg
/// n6.1.2 is a default configuration with no selective
/// disabling, so the full filter set exists there.)
/// mpv itself offers no built-in normalization either:
/// its own audio filters are the lavfi bridge,
/// scaletempo2 and rubberband, and its one level option
/// for downmixes, `audio-normalize-downmix`, defaults
/// to off and only ever makes a downmix quieter.
///
/// That leaves `equalizer` — a two-pole peaking EQ —
/// as the one audio filter present in every bundled
/// build, on every platform this setting is offered
/// on. [mpvDialogueEnhanceFilter] chains two bands:
///
///  * `f=300, g=-3` (Q 1) — a gentle cut in the
///    low-mid body where music energy masks speech.
///  * `f=3000, g=+5` (Q 1) — a lift in the presence
///    band, where the consonants that carry speech
///    intelligibility live.
///
/// Honest limits: this is a fixed spectral tilt, not
/// dynamic normalization. It shifts the balance toward
/// the voice but does not compress the level difference
/// between quiet and loud passages the way dynaudnorm
/// would, and a positive band gain can clip on passages
/// that are already loud (the FFmpeg documentation
/// warns of exactly that; +5 dB in one band is the
/// restraint chosen here). Restoring true normalization
/// means rebuilding the bundled libmpv with
/// `--enable-filter=dynaudnorm` in its FFmpeg
/// configuration — libmpv work (tool/libmpv), not an
/// app change.
///
/// ## The application is defensive
///
/// The dynaudnorm build did not merely lose the
/// filter: setting `af` threw, and the throw aborted
/// the whole open, so an enhancement had turned into a
/// start failure. [applyDialogueEnhanceFilter] is the
/// guard against that shape ever recurring: a rejected
/// filter is reported as a value, never thrown, and
/// the caller logs it and opens without the filter.
/// Playback always starts; at worst the enhancement
/// silently does nothing on a build that cannot run
/// it.
///
/// The choice is offered on the same platforms as the
/// volume boost (Android and the desktop builds; see
/// [showsDialogueEnhanceSetting]): the platforms whose
/// playback this app steers through mpv directly. iOS
/// stays without it — unmeasured there, and outside
/// the scope of the report this answers.
///
/// Whether the tilt makes a given title's dialogue
/// audible can only be judged by ear on a real device;
/// nothing here claims a measured result.
library;

/// The `af` value the player sets before open while the
/// dialogue enhancement is on: two chained `equalizer`
/// bands — the only audio filter present in every
/// bundled libmpv build (see the library comment for
/// the survey behind that). A low-mid cut at 300 Hz
/// (-3 dB, Q 1) under a presence lift at 3000 Hz
/// (+5 dB, Q 1). Written only when the setting is on,
/// so the off path leaves mpv's audio chain exactly as
/// it was.
const String mpvDialogueEnhanceFilter =
    'equalizer=f=300:t=q:w=1:g=-3,equalizer=f=3000:t=q:w=1:g=5';

/// The `af` value to set before open, or null to set
/// nothing: only an enabled enhancement writes the
/// property, so a playback with the setting off keeps
/// the audio chain exactly as it was before this setting
/// existed. The filter is independent of the volume
/// boost — `af` and `volume` are separate properties —
/// so the two combine freely.
String? mpvAudioFilterPropertyFor(bool enabled) =>
    enabled ? mpvDialogueEnhanceFilter : null;

/// How one attempt to pin the dialogue filter ended,
/// as reported by [applyDialogueEnhanceFilter].
enum DialogueFilterApplication {
  /// The setting was off: nothing was written, by
  /// design.
  notRequested,

  /// The filter was written and mpv accepted it.
  applied,

  /// mpv (or the platform channel to it) rejected the
  /// write. The open continues without the filter —
  /// see the library comment for the measured failure
  /// this guards against.
  rejected,
}

/// Pins the dialogue filter through [setAudioFilter]
/// (the player's `af` property write) when [enabled],
/// and reports how it went — without ever throwing.
///
/// The guard is the point: an enhancement must not be
/// able to fail a start. A rejected write (the bundled
/// libmpv lacking the filter is the measured case)
/// comes back as [DialogueFilterApplication.rejected]
/// and the caller logs it and opens unfiltered.
Future<DialogueFilterApplication> applyDialogueEnhanceFilter({
  required bool enabled,
  required Future<void> Function(String filter) setAudioFilter,
}) async {
  final filter = mpvAudioFilterPropertyFor(enabled);
  if (filter == null) return DialogueFilterApplication.notRequested;
  try {
    await setAudioFilter(filter);
    return DialogueFilterApplication.applied;
  } catch (_) {
    return DialogueFilterApplication.rejected;
  }
}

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
