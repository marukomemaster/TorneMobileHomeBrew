/// The subtitle (caption) display settings (owner
/// request, 2026-12-02): the viewer's stored choices for
/// how a playback's captions start and how they are
/// styled — a settings screen modelled on the caption
/// settings of another app the owner uses, cut down to
/// the parts this app can honestly offer.
///
/// What exists today, before this setting: the player
/// has a caption toggle (plan 53) that starts off on
/// every playback and is never persisted, and no style
/// choices at all — the bundled libmpv renders the ARIB
/// captions (decoded by libaribb24; see
/// tool/libmpv/README.md) with its own defaults. This
/// setting adds:
///
///  * a stored default for the toggle (on/off), read by
///    the player as the toggle's initial state;
///  * a text size, an outline/shadow choice, and a
///    background box (colour + opacity), applied before
///    open as mpv `sub-*` properties through a guarded
///    apply (see below).
///
/// ## What is deliberately not offered
///
/// The reference screen also has a font choice and a
/// "superimpose" (文字スーパー — news-flash telop)
/// section with test buttons. Neither is offered here:
///
///  * Fonts: the devices carry no Mincho / round-gothic
///    faces to switch to, and the captions' own style
///    information may override a requested face anyway
///    (see the ASS note below), so a font picker could
///    easily become a choice that does nothing.
///  * Superimpose is a separate data stream from the
///    captions; whether the bundled libmpv decodes it
///    at all is unmeasured. Unmeasured scope is not
///    implemented (AGENTS.md §6).
///
/// ## The ASS caveat — effectiveness is unverified
///
/// libaribb24 hands the captions to mpv as ASS
/// subtitles. mpv's manual is explicit that `sub-scale`
/// scales ASS subtitles too, so the text size is
/// expected to take effect. The outline and background
/// properties are a different matter: with mpv's
/// default `sub-ass-override=no`, libass renders ASS
/// with the styles the caption data itself carries,
/// and the `sub-border-*` / `sub-bg-color` values may
/// be overridden by them. This setting does NOT pin
/// `sub-ass-override` to force its styles through: that
/// would also discard the captions' own colours and
/// placement (speaker colours are part of the broadcast
/// information), an unmeasured trade the owner has not
/// asked for. So the outline and background choices are
/// offered as requests to the renderer whose effect on
/// real ARIB captions is **unverified on a real
/// device**; the settings screen says the same to the
/// viewer. If they prove inert on device, the follow-up
/// is a measured decision about `sub-ass-override`, not
/// a silent change here.
///
/// ## The background colour format
///
/// `sub-bg-color` takes mpv's `#AARRGGBB` form. The
/// alpha byte follows the ASS convention mpv documents
/// for its subtitle colours: 00 is fully opaque and FF
/// is fully transparent — the inverse of the usual
/// alpha reading. [mpvSubtitleBackgroundColor] converts
/// the viewer's opacity percent (how much of the box
/// shows) into that byte. The direction of this
/// convention on the bundled builds is part of the
/// unverified surface above; if a real device shows the
/// opacity running backwards, the fix is the one
/// conversion in this file.
///
/// ## The application is defensive
///
/// The style writes go through
/// [applySubtitleStyleProperties], never bare property
/// writes: each property is written in its own guard,
/// a rejection is collected and reported, and the open
/// continues without that property. That is the lesson
/// of the dialogue enhancement's first build (measured,
/// 2026-11-30): an `af` write mpv rejected threw and
/// aborted the whole open, turning an enhancement into
/// a start failure. `sub-*` are core mpv options, not
/// libavfilter filters, so a rejection is not expected
/// — the guard exists so that even an unexpected one
/// can never fail a start.
///
/// The defaults reproduce mpv's own defaults exactly
/// (medium size, the thick outline at border size 3, no
/// shadow, no background box), and
/// [mpvSubtitleStyleProperties] omits every value that
/// equals an mpv default — so a viewer who never opens
/// the subtitle settings gets an empty property map and
/// a playback start identical to the one before this
/// setting existed.
library;

/// How large the caption text renders. Applied as mpv's
/// `sub-scale`, a multiplier over the renderer's own
/// size; the stored form is the value's [name].
enum SubtitleTextSize {
  small,
  medium,
  large;

  /// The `sub-scale` value for this size, as the string
  /// written to mpv. Medium is mpv's own default (1), so
  /// it writes nothing (see
  /// [mpvSubtitleStyleProperties]).
  String get scaleProperty => switch (this) {
    SubtitleTextSize.small => '0.8',
    SubtitleTextSize.medium => '1',
    SubtitleTextSize.large => '1.3',
  };

  /// The short label the settings screen shows.
  String get label => switch (this) {
    SubtitleTextSize.small => '小',
    SubtitleTextSize.medium => '中',
    SubtitleTextSize.large => '大',
  };
}

/// Parses the stored form of the text size. Null, and
/// any name this build does not know — a newer build's
/// size, or corruption — read as [SubtitleTextSize.medium],
/// the renderer's own size.
SubtitleTextSize parseSubtitleTextSize(String? raw) {
  for (final size in SubtitleTextSize.values) {
    if (size.name == raw) return size;
  }
  return SubtitleTextSize.medium;
}

/// The caption text's outline / shadow treatment,
/// expressed through mpv's `sub-border-size` and
/// `sub-shadow-offset` (and `sub-border-style`, which
/// the background choice steers — see
/// [mpvSubtitleStyleProperties]). The stored form is
/// the value's [name].
enum SubtitleOutline {
  none,
  thinBorder,
  thickBorder,
  shadow;

  /// The `sub-border-size` this treatment writes: the
  /// outline's thickness in the renderer's units.
  /// [thickBorder] is mpv's own default (3).
  String get borderSizeProperty => switch (this) {
    SubtitleOutline.none => '0',
    SubtitleOutline.thinBorder => '1.5',
    SubtitleOutline.thickBorder => '3',
    SubtitleOutline.shadow => '1',
  };

  /// The `sub-shadow-offset` this treatment writes: only
  /// [shadow] moves the shadow off the glyph (mpv's
  /// default is 0, no visible offset).
  String get shadowOffsetProperty => switch (this) {
    SubtitleOutline.shadow => '3',
    _ => '0',
  };

  /// The label the settings screen shows.
  String get label => switch (this) {
    SubtitleOutline.none => 'なし',
    SubtitleOutline.thinBorder => '縁取り（細め）',
    SubtitleOutline.thickBorder => '縁取り（太め）',
    SubtitleOutline.shadow => '影（右下）',
  };
}

/// Parses the stored form of the outline choice. Null
/// and unknown names read as [SubtitleOutline.thickBorder],
/// mpv's own default rendering.
SubtitleOutline parseSubtitleOutline(String? raw) {
  for (final outline in SubtitleOutline.values) {
    if (outline.name == raw) return outline;
  }
  return SubtitleOutline.thickBorder;
}

/// The colour of the box drawn behind the caption text
/// (with [SubtitleBackgroundOpacity]). The stored form
/// is the value's [name].
enum SubtitleBackgroundColor {
  black,
  navy,
  gray;

  /// The RRGGBB part of the `sub-bg-color` value.
  String get rgbHex => switch (this) {
    SubtitleBackgroundColor.black => '000000',
    SubtitleBackgroundColor.navy => '000040',
    SubtitleBackgroundColor.gray => '404040',
  };

  /// The label the settings screen shows.
  String get label => switch (this) {
    SubtitleBackgroundColor.black => '黒',
    SubtitleBackgroundColor.navy => '濃紺',
    SubtitleBackgroundColor.gray => '濃グレー',
  };
}

/// Parses the stored form of the background colour.
/// Null and unknown names read as
/// [SubtitleBackgroundColor.black].
SubtitleBackgroundColor parseSubtitleBackgroundColor(String? raw) {
  for (final color in SubtitleBackgroundColor.values) {
    if (color.name == raw) return color;
  }
  return SubtitleBackgroundColor.black;
}

/// How strongly the background box shows, as the
/// opacity the viewer picks. [none] draws no box at
/// all — the background colour is then inert. The
/// stored form is the value's [name].
enum SubtitleBackgroundOpacity {
  none,
  light,
  standard,
  strong,
  opaque;

  /// The opacity as a percent: how much of the box
  /// colour covers the picture.
  int get percent => switch (this) {
    SubtitleBackgroundOpacity.none => 0,
    SubtitleBackgroundOpacity.light => 40,
    SubtitleBackgroundOpacity.standard => 65,
    SubtitleBackgroundOpacity.strong => 85,
    SubtitleBackgroundOpacity.opaque => 100,
  };

  /// The label the settings screen shows.
  String get label => switch (this) {
    SubtitleBackgroundOpacity.none => 'なし (0%)',
    SubtitleBackgroundOpacity.light => '薄め (40%)',
    SubtitleBackgroundOpacity.standard => '標準 (65%)',
    SubtitleBackgroundOpacity.strong => '濃いめ (85%)',
    SubtitleBackgroundOpacity.opaque => '不透明 (100%)',
  };
}

/// Parses the stored form of the background opacity.
/// Null and unknown names read as
/// [SubtitleBackgroundOpacity.none] — no box, the
/// rendering this app has always had.
SubtitleBackgroundOpacity parseSubtitleBackgroundOpacity(String? raw) {
  for (final opacity in SubtitleBackgroundOpacity.values) {
    if (opacity.name == raw) return opacity;
  }
  return SubtitleBackgroundOpacity.none;
}

/// The viewer's subtitle choices, as stored (see
/// app/providers.dart for the keys) and as snapshotted
/// by the player screen when it opens. The defaults
/// reproduce the behaviour before this setting existed:
/// captions start off, and every style value equals
/// mpv's own default, so nothing is written.
class SubtitleSettings {
  const SubtitleSettings({
    this.defaultOn = false,
    this.textSize = SubtitleTextSize.medium,
    this.outline = SubtitleOutline.thickBorder,
    this.backgroundColor = SubtitleBackgroundColor.black,
    this.backgroundOpacity = SubtitleBackgroundOpacity.none,
  });

  /// Whether a playback starts with captions on. The
  /// player reads this as its caption toggle's initial
  /// state; toggling during playback never writes back
  /// (the toggle stays session-only, as in plan 53).
  final bool defaultOn;

  /// The caption text size.
  final SubtitleTextSize textSize;

  /// The outline / shadow treatment.
  final SubtitleOutline outline;

  /// The background box colour.
  final SubtitleBackgroundColor backgroundColor;

  /// The background box opacity; [SubtitleBackgroundOpacity.none]
  /// draws no box.
  final SubtitleBackgroundOpacity backgroundOpacity;

  /// Whether a background box is drawn at all.
  bool get hasBackground => backgroundOpacity != SubtitleBackgroundOpacity.none;

  SubtitleSettings copyWith({
    bool? defaultOn,
    SubtitleTextSize? textSize,
    SubtitleOutline? outline,
    SubtitleBackgroundColor? backgroundColor,
    SubtitleBackgroundOpacity? backgroundOpacity,
  }) {
    return SubtitleSettings(
      defaultOn: defaultOn ?? this.defaultOn,
      textSize: textSize ?? this.textSize,
      outline: outline ?? this.outline,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SubtitleSettings &&
      other.defaultOn == defaultOn &&
      other.textSize == textSize &&
      other.outline == outline &&
      other.backgroundColor == backgroundColor &&
      other.backgroundOpacity == backgroundOpacity;

  @override
  int get hashCode => Object.hash(
    defaultOn,
    textSize,
    outline,
    backgroundColor,
    backgroundOpacity,
  );
}

/// The `sub-bg-color` value for a background choice:
/// `#AARRGGBB`, where the alpha byte follows the ASS
/// convention mpv documents for subtitle colours — 00
/// fully opaque, FF fully transparent (see the library
/// comment for the caveat). The viewer's opacity
/// percent therefore maps to the inverted byte:
/// 40% → 99, 65% → 59, 85% → 26, 100% → 00.
String mpvSubtitleBackgroundColor(
  SubtitleBackgroundColor color,
  SubtitleBackgroundOpacity opacity,
) {
  final alpha = ((100 - opacity.percent) * 255 / 100).round();
  final alphaHex = alpha.toRadixString(16).padLeft(2, '0').toUpperCase();
  return '#$alphaHex${color.rgbHex}';
}

/// The mpv properties a playback pins before open for
/// [settings], as an ordered name → value map (the
/// order is the write order). Values equal to mpv's own
/// defaults are omitted, so the default settings yield
/// an empty map and the start is exactly as it was
/// before this setting existed:
///
///  * `sub-scale` — only a non-medium [SubtitleSettings.textSize].
///  * `sub-border-size` — only an outline whose size
///    differs from mpv's default 3.
///  * `sub-shadow-offset` — only the shadow treatment.
///  * `sub-border-style` / `sub-bg-color` — only when a
///    background box is chosen: the style switches to
///    `background-box` (the mode in which mpv draws a
///    box behind the text while keeping the outline /
///    shadow, unlike `opaque-box`, which replaces them)
///    and the colour carries the chosen opacity.
///
/// The caption default ([SubtitleSettings.defaultOn])
/// is not a property here: it steers the player's
/// caption selection (the plan-53 path), not a `sub-*`
/// write.
Map<String, String> mpvSubtitleStyleProperties(SubtitleSettings settings) {
  final properties = <String, String>{};
  if (settings.textSize != SubtitleTextSize.medium) {
    properties['sub-scale'] = settings.textSize.scaleProperty;
  }
  if (settings.outline.borderSizeProperty !=
      SubtitleOutline.thickBorder.borderSizeProperty) {
    properties['sub-border-size'] = settings.outline.borderSizeProperty;
  }
  if (settings.outline.shadowOffsetProperty != '0') {
    properties['sub-shadow-offset'] = settings.outline.shadowOffsetProperty;
  }
  if (settings.hasBackground) {
    properties['sub-border-style'] = 'background-box';
    properties['sub-bg-color'] = mpvSubtitleBackgroundColor(
      settings.backgroundColor,
      settings.backgroundOpacity,
    );
  }
  return properties;
}

/// How one guarded application of the subtitle style
/// ended, as reported by [applySubtitleStyleProperties]:
/// the property names mpv accepted, and the ones it
/// refused. Both lists are in write order.
class SubtitleStyleApplication {
  const SubtitleStyleApplication({
    required this.applied,
    required this.rejected,
  });

  /// Properties written and accepted.
  final List<String> applied;

  /// Properties whose write threw; the open continued
  /// without them.
  final List<String> rejected;
}

/// Writes [properties] through [setProperty] (the
/// player's property write), one guard per property,
/// and reports how each went — without ever throwing.
///
/// The guard is the point (see the library comment): a
/// style request must not be able to fail a start. A
/// rejected write is collected into
/// [SubtitleStyleApplication.rejected] and the caller
/// logs it and opens without that property.
Future<SubtitleStyleApplication> applySubtitleStyleProperties({
  required Map<String, String> properties,
  required Future<void> Function(String name, String value) setProperty,
}) async {
  final applied = <String>[];
  final rejected = <String>[];
  for (final entry in properties.entries) {
    try {
      await setProperty(entry.key, entry.value);
      applied.add(entry.key);
    } catch (_) {
      rejected.add(entry.key);
    }
  }
  return SubtitleStyleApplication(applied: applied, rejected: rejected);
}
