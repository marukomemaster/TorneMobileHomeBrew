/// Player next-episode auto-play policy (user-fork
/// addition; not part of the upstream plans): when a
/// recording finishes and the next episode of the same
/// series is among the recordings, start it without the
/// viewer going back to the title list — the "next
/// episode in the folder plays automatically" behaviour
/// of another app the owner uses, rebuilt on what this
/// app actually holds.
///
/// This app has no series folders: the recorded list is
/// flat, and a title's text is the only series evidence
/// there is. The series identity is therefore read from
/// the title itself, the way a viewer reads it:
///
/// * the series key ([episodeSeriesKey]) is the title
/// with its leading broadcast marks stripped and its
/// episode-number notation dealt with: a notation in
/// the middle cuts the title there (everything after
/// the number is episode furniture — the episode's
/// own subtitle above all), a notation at the very
/// head is removed alone (the name follows it there:
/// 「第58回NHK杯」), and a trailing quoted episode
/// subtitle is removed when the title carries no
/// number;
/// * the episode number ([episodeNumberOf]) is that
/// first notation's number.
///
/// The next episode ([nextEpisodeIndex]) is then, among
/// the recordings sharing the current title's series
/// key:
///
/// * when the current title's number is readable, the
/// smallest larger number — the list's order and the
/// broadcast dates play no part, so episodes recorded
/// out of order still chain correctly;
/// * when it is not, the earliest broadcast after the
/// current title's own broadcast.
///
/// Deliberate limits of this first version, all of them
/// consequences of reading identity from title text:
///
/// * **Re-runs are not a separate lane.** The reference
/// app keeps re-runs apart; here a re-run is told from
/// an original run only by its title text. The
/// numbered path never falls back to broadcast order,
/// so a re-run of an early episode recorded after the
/// finale is not offered as the finale's "next" — but
/// a re-run whose title carries no number can still
/// chain by date from an unnumbered current title.
/// * A numbered current title whose next episode was
/// recorded without a number in its title is not
/// found: the numbered path governs, and it only
/// reads numbered candidates.
/// * Two different series whose titles normalise to the
/// same key would chain into each other. The marks
/// and notations stripped are the ones episode
/// furniture uses, so this needs a genuine title
/// collision, not just a shared genre word.
///
/// Everything here is pure: the player screen snapshots
/// the setting, feeds the record targets it already
/// holds and its position / completion signals through
/// these functions, and acts on the answers (see
/// player_screen.dart). A policy answer of "nothing"
/// is always safe — no card, no switch.
library;

/// How long before a recording's end the next-episode
/// card shows: the reference app's 15 seconds, long
/// enough to read the next title's name and dismiss
/// the card, short enough not to sit over the climax.
const Duration nextEpisodeLeadIn = Duration(seconds: 15);

/// One recording as the next-episode decision sees it:
/// its title as the recorded list carries it, and the
/// broadcast start the unit recorded for it (the
/// scheduled start; null when the listing carries
/// none, which only costs the title the date-ordered
/// path).
typedef EpisodeCandidate = ({String title, DateTime? broadcastStart});

/// An episode-number notation: 第N話 / 第N回 / 第N夜
/// (the units episode furniture uses in this app's
/// listings), or a #N / ＃N counter. Digits may be
/// halfwidth or fullwidth. The first match in a title
/// is the title's episode number — a later match
/// belongs to the episode's subtitle (a 「第2話」quoted
/// inside the story title is the story's, not the
/// episode's).
final RegExp _episodeNumberPattern = RegExp(
  r'第([0-9０-９]+)[話回夜]|#([0-9]+)|＃([0-9０-９]+)',
);

/// A leading broadcast mark: a bracketed group of up
/// to six characters in any of the three bracket
/// pairs the listings use — ASCII [ ], the black
/// lenticular pair (U+3010 / U+3011) and the fullwidth
/// pair (U+FF3B / U+FF3D) — the forms the broadcast-
/// text normaliser produces from the ARIB marks. Six,
/// not the four of the home bubble's display cleanup
/// (korosukeLineTitle): a mark left in the key only
/// breaks the series when it is not on every episode,
/// and premiere marks (the five-character "first
/// broadcast in Japan" mark) run to five. The pattern
/// spells the non-ASCII brackets as \u escapes so the
/// source carries no literal bracketed group.
final RegExp _leadingMarkPattern = RegExp(
  '^(?:\\[([^\\]]{1,6})\\]|'
  '\u3010([^\u3011]{1,6})\u3011|'
  '\uFF3B([^\uFF3D]{1,6})\uFF3D)\\s*',
);

/// A trailing quoted episode subtitle: 「…」 or 『…』
/// at the very end of a title, preceded by whitespace
/// — the shape an episode's own story title takes when
/// the programme title carries no episode number
/// (「番組名 『燃える事件』」). The whitespace
/// requirement is what keeps a quote that belongs to
/// the series name itself (「連続テレビ小説『あんぱん』」,
/// where the quote follows the name directly) out of
/// the strip. The strip also only runs when at least
/// two characters of series name stand in front of
/// the whitespace, so a title that is only a quote
/// keeps its whole text as its key.
final RegExp _trailingQuotedSubtitlePattern = RegExp(
  r'[\s　]+[「『][^「『」』]*[」』]\s*$',
);

/// Trailing separators a cut leaves behind (the space
/// before a number, a ・ or dash that joined the
/// episode furniture to the name).
final RegExp _trailingSeparatorsPattern = RegExp(r'[\s　・―\-:：~〜]+$');

/// Fullwidth digits in a key, folded to halfwidth so
/// the same series written with either digit width
/// keys alike.
String _foldDigits(String text) => text.replaceAllMapped(
  RegExp(r'[０-９]'),
  (match) => String.fromCharCode(match[0]!.codeUnitAt(0) - 0xFEE0),
);

int _parseEpisodeDigits(String digits) =>
    int.parse(_foldDigits(digits).replaceAll(RegExp(r'[^0-9]'), ''));

/// The episode number [title] carries: the number of
/// its first episode-number notation (see
/// [_episodeNumberPattern]), or null when the title
/// carries none. Numbers are read wherever in the
/// title the notation stands — the head marks are not
/// stripped first, because a notation inside a leading
/// mark is not a shape the listings produce.
int? episodeNumberOf(String title) {
  final match = _episodeNumberPattern.firstMatch(title);
  if (match == null) return null;
  final digits = match.group(1) ?? match.group(2) ?? match.group(3);
  if (digits == null || digits.isEmpty) return null;
  return _parseEpisodeDigits(digits);
}

/// The series key of [title]: the identity two
/// recordings of one series share, read from the
/// title (see the library comment for the rules and
/// their limits). Never empty for a non-empty title:
/// a title that is nothing but marks and a number
/// keys on its trimmed original rather than on
/// nothing, so it can only ever chain to an identical
/// title.
String episodeSeriesKey(String title) {
  var key = title.trim();
  // Leading broadcast marks, as many as the title
  // stacks ([新][字]…).
  while (true) {
    final match = _leadingMarkPattern.firstMatch(key);
    if (match == null) break;
    key = key.substring(match.end).trim();
  }
  // The first episode-number notation: in the middle
  // of the title it cuts there (the number and
  // everything after it is episode furniture); at the
  // very head only the notation is removed, because
  // the series name follows it (「第58回NHK杯」).
  final numberMatch = _episodeNumberPattern.firstMatch(key);
  if (numberMatch != null && numberMatch.start > 0) {
    key = key.substring(0, numberMatch.start);
  } else if (numberMatch != null) {
    key = key.substring(numberMatch.end).trim();
    // A head notation leaves the name bare; an episode
    // subtitle can still ride at its end in quotes.
    final quoted = _trailingQuotedSubtitlePattern.firstMatch(key);
    if (quoted != null && quoted.start >= 2) {
      key = key.substring(0, quoted.start);
    }
  } else {
    // No number: an episode subtitle can still ride
    // at the end in quotes. Strip one trailing quoted
    // group, but only when a real series name (two or
    // more characters) stays in front of it.
    final quoted = _trailingQuotedSubtitlePattern.firstMatch(key);
    if (quoted != null && quoted.start >= 2) {
      key = key.substring(0, quoted.start);
    }
  }
  key = key.replaceAll(_trailingSeparatorsPattern, '').trim();
  key = _foldDigits(key);
  if (key.isEmpty) return title.trim();
  return key;
}

/// The index into [candidates] of the next episode
/// after [currentIndex], or null when there is none
/// (see the library comment for the selection rules).
/// [candidates] are the player's record targets in
/// the recorded list's order; the answer is an index
/// into that same list, ready for the player's
/// in-place switch.
int? nextEpisodeIndex({
  required List<EpisodeCandidate> candidates,
  required int currentIndex,
}) {
  if (currentIndex < 0 || currentIndex >= candidates.length) return null;
  final current = candidates[currentIndex];
  final currentKey = episodeSeriesKey(current.title);
  final currentNumber = episodeNumberOf(current.title);

  bool sameSeries(int i) =>
      i != currentIndex && episodeSeriesKey(candidates[i].title) == currentKey;

  if (currentNumber != null) {
    // The numbered path: the smallest larger number.
    // Ties (the same episode recorded twice) go to
    // the earlier broadcast, then to the list's own
    // order, so the answer is stable.
    int? best;
    int? bestNumber;
    for (var i = 0; i < candidates.length; i++) {
      if (!sameSeries(i)) continue;
      final number = episodeNumberOf(candidates[i].title);
      if (number == null || number <= currentNumber) continue;
      if (best == null || number < bestNumber!) {
        best = i;
        bestNumber = number;
        continue;
      }
      if (number == bestNumber) {
        final bestStart = candidates[best].broadcastStart;
        final start = candidates[i].broadcastStart;
        if (start != null && (bestStart == null || start.isBefore(bestStart))) {
          best = i;
        }
      }
    }
    return best;
  }

  // The date path: the earliest broadcast after the
  // current title's own. A current title without a
  // broadcast start cannot be ordered, so it chains
  // to nothing.
  final currentStart = current.broadcastStart;
  if (currentStart == null) return null;
  int? best;
  DateTime? bestStart;
  for (var i = 0; i < candidates.length; i++) {
    if (!sameSeries(i)) continue;
    final start = candidates[i].broadcastStart;
    if (start == null || !start.isAfter(currentStart)) continue;
    if (best == null || start.isBefore(bestStart!)) {
      best = i;
      bestStart = start;
    }
  }
  return best;
}

/// Whether the next-episode card shows: the setting
/// is on, this is a recording with a next episode,
/// the viewer has not dismissed the card for this
/// title, playback is running and has not completed,
/// and the position is inside the lead-in window
/// before the end. Position-based only (the spec's
/// terms): a seek into the window shows the card, a
/// seek back out of it hides it again.
bool nextEpisodeCardShouldShow({
  required bool enabled,
  required bool live,
  required bool playing,
  required bool completed,
  required bool dismissed,
  required bool hasNext,
  required Duration position,
  required Duration duration,
}) {
  if (!enabled || live || !hasNext || dismissed) return false;
  if (!playing || completed) return false;
  if (duration <= Duration.zero) return false;
  return position >= duration - nextEpisodeLeadIn;
}

/// Whether a natural completion starts the next
/// episode: the setting is on, this is a recording
/// with a next episode, the viewer has not dismissed
/// the card for this title (dismissing the card is
/// dismissing the auto-play — the card is the
/// auto-play's notice), and no switch is already in
/// flight. The completion event itself is the
/// caller's trigger; a manual stop or close never
/// reaches this decision, and a seek — however close
/// to the end it lands — is not a completion.
bool nextEpisodeAutoPlayShouldRun({
  required bool enabled,
  required bool live,
  required bool dismissed,
  required bool hasNext,
  required bool switchInFlight,
}) {
  if (!enabled || live || dismissed || switchInFlight) return false;
  return hasNext;
}
