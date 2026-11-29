/// The playback volume boost (owner request, 2026-11-30):
/// how far past the usual 100% a playback may start.
///
/// The failure it answers: some recordings — movies above
/// all — play far quieter than everything else on the
/// Windows build (owner report, 2026-11-30). The assumed
/// shape — a guess, marked as such; the streams were not
/// measured — is a 5.1-channel source downmixed to stereo,
/// which leaves the dialogue (the centre channel's
/// content) low against the rest.
///
/// mpv itself can go louder: its `volume` property is
/// capped by `volume-max` (mpv's own default ceiling is
/// 130), and media_kit's `Player.setVolume` writes that
/// property without clamping of its own. What caps the
/// viewer at 100% is media_kit_video's built-in controls:
/// the desktop slider tops out at 100 and the volume keys,
/// scroll and mute handling all clamp to 0–100, with no
/// way to widen them from outside. So the reach past 100%
/// is this app's own: a settings choice (the [VolumeBoost]
/// levels) that the player applies before open, on top of
/// raising `volume-max` to [maxPlaybackVolume] so the
/// chosen level sits inside the range mpv accepts.
///
/// The boost is a starting level, not a separate gain
/// stage: it writes the playback's volume once, before
/// open. The built-in controls keep working exactly as
/// before in their 0–100 range; touching them sets an
/// absolute volume in that range and so replaces the boost
/// for the rest of that playback. The next playback
/// applies the stored boost again.
///
/// The choice is offered on the same platforms as the
/// decode mode (Android and the desktop builds; see
/// [showsVolumeBoostSetting]): the platforms whose
/// playback this app steers through mpv directly. iOS
/// stays without it — unmeasured there, and outside the
/// scope of the report this answers.
library;

/// The loudest volume a playback may start at, in mpv's
/// percent units: the ceiling the boost levels reach and
/// the value `volume-max` is raised to before open.
const double maxPlaybackVolume = 200.0;

/// The `volume-max` value to set before open, so a stored
/// boost level is inside the range mpv accepts (see
/// [maxPlaybackVolume]).
const String mpvVolumeMaxProperty = '200';

/// How far past the usual 100% a playback starts (see the
/// library comment). The stored form is the value's [name].
enum VolumeBoost {
  none,
  x125,
  x150,
  x175,
  x200;

  /// The volume this level starts a playback at, in mpv's
  /// percent units.
  double get volume => switch (this) {
    VolumeBoost.none => 100,
    VolumeBoost.x125 => 125,
    VolumeBoost.x150 => 150,
    VolumeBoost.x175 => 175,
    VolumeBoost.x200 => maxPlaybackVolume,
  };

  /// [volume] as a whole percent, for labels and for the
  /// mpv property value.
  int get percent => volume.round();

  /// The short label the settings screen shows for this
  /// level.
  String get shortLabel => switch (this) {
    VolumeBoost.none => 'なし',
    VolumeBoost.x125 => '125%',
    VolumeBoost.x150 => '150%',
    VolumeBoost.x175 => '175%',
    VolumeBoost.x200 => '200%',
  };

  /// What choosing this level does, in viewer terms: the
  /// settings screen's explanation and the picker dialog's
  /// per-level subtitle.
  String get description => switch (this) {
    VolumeBoost.none => '通常の音量 (100%) で再生を始めます。',
    _ => '再生開始時の音量を $percent% に引き上げます。',
  };
}

/// Parses the stored form of the setting (the level's
/// name, as written by the settings notifier). Null, and
/// any name this build does not know — a newer build's
/// level, or corruption — read as [VolumeBoost.none],
/// never as an unreviewed loudness.
VolumeBoost parseVolumeBoost(String? raw) {
  for (final boost in VolumeBoost.values) {
    if (boost.name == raw) return boost;
  }
  return VolumeBoost.none;
}

/// The `volume` value to set before open, or null to set
/// nothing: only a real boost writes the property, so the
/// unboosted path keeps mpv's default exactly as it was.
String? mpvVolumePropertyFor(VolumeBoost boost) =>
    boost == VolumeBoost.none ? null : '${boost.percent}';

/// Whether the settings screen offers the boost choice on
/// the running platform: Android and the desktop platforms
/// (Windows / macOS / Linux) show it; iOS does not (see
/// the library comment for the reasoning). The platform
/// flags are passed in rather than read here, so the gate
/// stays a pure, testable decision.
bool showsVolumeBoostSetting({
  required bool isAndroid,
  required bool isMacOS,
  required bool isLinux,
  required bool isWindows,
}) => isAndroid || isMacOS || isLinux || isWindows;
