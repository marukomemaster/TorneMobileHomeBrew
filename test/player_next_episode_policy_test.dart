/// Player next-episode auto-play policy tests
/// (user-fork addition): the series key's
/// normalisation, the episode number's extraction,
/// the next episode's selection (numbered and
/// date-ordered), and the card / auto-play decisions.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/player_next_episode_policy.dart';

/// Lets the notifier's asynchronous restore settle.
Future<void> flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('episodeNumberOf', () {
    test('reads 第N話 with halfwidth and fullwidth digits', () {
      expect(episodeNumberOf('ドラマ 第3話'), 3);
      expect(episodeNumberOf('ドラマ 第１２話'), 12);
    });

    test('reads 第N回 and 第N夜', () {
      expect(episodeNumberOf('第58回NHK杯'), 58);
      expect(episodeNumberOf('時代劇 第7夜'), 7);
    });

    test('reads #N and ＃N counters', () {
      expect(episodeNumberOf('アニメ #5'), 5);
      expect(episodeNumberOf('アニメ ＃７'), 7);
    });

    test('the first notation wins over one in the subtitle', () {
      expect(episodeNumberOf('ドラマ 第3話 「第2話の男」'), 3);
    });

    test('no notation reads as null', () {
      expect(episodeNumberOf('ニュースウォッチ9'), isNull);
      expect(episodeNumberOf('映画「星空の約束」'), isNull);
      expect(episodeNumberOf(''), isNull);
    });
  });

  group('episodeSeriesKey', () {
    test('episodes of one series share a key', () {
      final a = episodeSeriesKey('ドラマ「静かな午後」 第3話');
      final b = episodeSeriesKey('ドラマ「静かな午後」 第4話');
      expect(a, b);
      expect(a, 'ドラマ「静かな午後」');
    });

    test('leading broadcast marks are stripped', () {
      expect(episodeSeriesKey('[新]ドラマ 第1話'), 'ドラマ');
      // The black-lenticular pair, spelled with \u
      // escapes (a literal bracketed group does not
      // survive this file's path into the repo).
      expect(episodeSeriesKey('\u3010字\u3011ドラマ 第2話'), 'ドラマ');
      expect(episodeSeriesKey('[新][字]ドラマ 第2話'), 'ドラマ');
      expect(episodeSeriesKey('［新］ドラマ 第2話'), 'ドラマ');
      expect(episodeSeriesKey('\u3010日本初放送\u3011ドラマ 第1話'), 'ドラマ');
    });

    test('a marked premiere and an unmarked episode still share a key', () {
      expect(episodeSeriesKey('[新]ドラマ 第1話'), episodeSeriesKey('ドラマ 第2話'));
    });

    test('everything after the number is episode furniture', () {
      expect(episodeSeriesKey('ドラマ 第3話 「燃える事件」'), 'ドラマ');
      expect(episodeSeriesKey('ドラマ 第3話 決戦の日'), 'ドラマ');
    });

    test('a trailing quoted subtitle is stripped when there is no number', () {
      expect(episodeSeriesKey('番組名 『燃える事件』'), '番組名');
      expect(episodeSeriesKey('番組名 「決戦」'), '番組名');
    });

    test('a quote belonging to the series name is kept', () {
      expect(episodeSeriesKey('連続テレビ小説『あんぱん』'), '連続テレビ小説『あんぱん』');
      expect(episodeSeriesKey('ドラマ「静かな午後」'), 'ドラマ「静かな午後」');
    });

    test('#N keys on the name alone', () {
      expect(episodeSeriesKey('アニメ #5'), 'アニメ');
    });

    test('a head notation is removed alone, the name follows it', () {
      expect(episodeSeriesKey('第58回NHK杯'), 'NHK杯');
      expect(episodeSeriesKey('第59回NHK杯'), 'NHK杯');
    });

    test('a title that is nothing but its number keys on itself', () {
      // The fallback in the policy's contract: never
      // the empty key.
      expect(episodeSeriesKey('第3話'), '第3話');
    });

    test('unnumbered titles key on themselves', () {
      expect(episodeSeriesKey('ニュースウォッチ9'), 'ニュースウォッチ9');
      expect(episodeSeriesKey(' ドラマ '), 'ドラマ');
    });

    test('different series key differently', () {
      expect(episodeSeriesKey('ドラマA 第1話'), isNot(episodeSeriesKey('ドラマB 第1話')));
    });

    test('fullwidth digits in the name fold to halfwidth', () {
      expect(
        episodeSeriesKey('ニュースウォッチ９ 第2話'),
        episodeSeriesKey('ニュースウォッチ9 第3話'),
      );
    });
  });

  group('nextEpisodeIndex', () {
    EpisodeCandidate ep(String title, [String? start]) => (
      title: title,
      broadcastStart: start == null ? null : DateTime.parse(start),
    );

    test('the next number up is the next episode', () {
      final candidates = [
        ep('ドラマ 第2話', '2026-11-23T22:00:00'),
        ep('ドラマ 第3話', '2026-11-30T22:00:00'),
        ep('ドラマ 第4話', '2026-12-07T22:00:00'),
      ];
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 1), 2);
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 2), isNull);
    });

    test('list order does not matter on the numbered path', () {
      final candidates = [
        ep('ドラマ 第4話', '2026-12-07T22:00:00'),
        ep('ドラマ 第2話', '2026-11-23T22:00:00'),
        ep('ドラマ 第3話', '2026-11-30T22:00:00'),
      ];
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 1), 2);
    });

    test('a gap in the numbers still chains to the next recorded one', () {
      final candidates = [ep('ドラマ 第3話'), ep('ドラマ 第5話')];
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 0), 1);
    });

    test('other series are not candidates', () {
      final candidates = [
        ep('ドラマ 第3話', '2026-11-30T22:00:00'),
        ep('別ドラマ 第4話', '2026-12-07T22:00:00'),
        ep('ニュース', '2026-12-07T21:00:00'),
      ];
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 0), isNull);
    });

    test('a re-run of an early episode is not the finale\u2019s next', () {
      // The re-run was broadcast (and recorded) after
      // the finale, but its number is smaller: the
      // numbered path governs and does not fall back
      // to broadcast order (the policy's recorded
      // limit — re-runs are not a separate lane, but
      // they are not promoted either).
      final candidates = [
        ep('ドラマ 第12話', '2026-12-01T22:00:00'),
        ep('ドラマ 第1話', '2026-12-08T22:00:00'),
      ];
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 0), isNull);
    });

    test('an unnumbered later episode does not serve a numbered current', () {
      final candidates = [
        ep('ドラマ 第3話', '2026-11-30T22:00:00'),
        ep('ドラマ 特別編', '2026-12-07T22:00:00'),
      ];
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 0), isNull);
    });

    test('an unnumbered current chains by broadcast order', () {
      final candidates = [
        ep('バラエティ特番', '2026-11-30T19:00:00'),
        ep('バラエティ特番', '2026-11-16T19:00:00'),
        ep('バラエティ特番', '2026-12-07T19:00:00'),
      ];
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 0), 2);
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 2), isNull);
    });

    test('an unnumbered current without a broadcast start chains nowhere', () {
      final candidates = [ep('バラエティ特番'), ep('バラエティ特番', '2026-12-07T19:00:00')];
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 0), isNull);
    });

    test('a duplicate episode goes to the earlier broadcast', () {
      final candidates = [
        ep('ドラマ 第3話', '2026-11-30T22:00:00'),
        ep('ドラマ 第4話', '2026-12-08T22:00:00'),
        ep('ドラマ 第4話', '2026-12-07T22:00:00'),
      ];
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 0), 2);
    });

    test('marks on one episode do not break the chain', () {
      final candidates = [
        ep('[新]ドラマ 第1話', '2026-11-23T22:00:00'),
        ep('ドラマ 第2話', '2026-11-30T22:00:00'),
      ];
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 0), 1);
    });

    test('an out-of-range current index answers null', () {
      final candidates = [ep('ドラマ 第1話')];
      expect(nextEpisodeIndex(candidates: candidates, currentIndex: 5), isNull);
      expect(
        nextEpisodeIndex(candidates: candidates, currentIndex: -1),
        isNull,
      );
      expect(nextEpisodeIndex(candidates: const [], currentIndex: 0), isNull);
    });
  });

  group('nextEpisodeCardShouldShow', () {
    const duration = Duration(minutes: 30);

    bool show({
      bool enabled = true,
      bool live = false,
      bool playing = true,
      bool completed = false,
      bool dismissed = false,
      bool hasNext = true,
      Duration position = const Duration(minutes: 29, seconds: 50),
      Duration dur = duration,
    }) => nextEpisodeCardShouldShow(
      enabled: enabled,
      live: live,
      playing: playing,
      completed: completed,
      dismissed: dismissed,
      hasNext: hasNext,
      position: position,
      duration: dur,
    );

    test('shows inside the lead-in window', () {
      expect(show(), isTrue);
      expect(show(position: duration - nextEpisodeLeadIn), isTrue);
    });

    test('stays hidden before the window', () {
      expect(
        show(
          position: duration - nextEpisodeLeadIn - const Duration(seconds: 1),
        ),
        isFalse,
      );
    });

    test('every guard hides it', () {
      expect(show(enabled: false), isFalse);
      expect(show(live: true), isFalse);
      expect(show(playing: false), isFalse);
      expect(show(completed: true), isFalse);
      expect(show(dismissed: true), isFalse);
      expect(show(hasNext: false), isFalse);
      expect(show(dur: Duration.zero), isFalse);
    });
  });

  group('nextEpisodeAutoPlayShouldRun', () {
    bool run({
      bool enabled = true,
      bool live = false,
      bool dismissed = false,
      bool hasNext = true,
      bool switchInFlight = false,
    }) => nextEpisodeAutoPlayShouldRun(
      enabled: enabled,
      live: live,
      dismissed: dismissed,
      hasNext: hasNext,
      switchInFlight: switchInFlight,
    );

    test('runs on a plain completion', () {
      expect(run(), isTrue);
    });

    test('every guard stops it', () {
      expect(run(enabled: false), isFalse);
      expect(run(live: true), isFalse);
      expect(run(dismissed: true), isFalse);
      expect(run(hasNext: false), isFalse);
      expect(run(switchInFlight: true), isFalse);
    });
  });

  group('NextEpisodeAutoPlayNotifier persistence', () {
    late InMemoryKeyValueStore keyValues;

    setUp(() {
      keyValues = InMemoryKeyValueStore();
    });

    ProviderContainer makeContainer() {
      final container = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(keyValues)],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('nothing stored means on (the default)', () async {
      final container = makeContainer();
      expect(container.read(nextEpisodeAutoPlayProvider), isTrue);
      await flush();
      expect(container.read(nextEpisodeAutoPlayProvider), isTrue);
    });

    test('a stored false is restored', () async {
      await keyValues.write('next_episode_autoplay_enabled', 'false');
      final container = makeContainer();
      container.read(nextEpisodeAutoPlayProvider);
      await flush();
      expect(container.read(nextEpisodeAutoPlayProvider), isFalse);
    });

    test('a stored true is restored', () async {
      await keyValues.write('next_episode_autoplay_enabled', 'true');
      final container = makeContainer();
      container.read(nextEpisodeAutoPlayProvider);
      await flush();
      expect(container.read(nextEpisodeAutoPlayProvider), isTrue);
    });

    test('set writes through to the store', () async {
      final container = makeContainer();
      final notifier = container.read(nextEpisodeAutoPlayProvider.notifier);
      await flush();

      await notifier.set(false);
      expect(container.read(nextEpisodeAutoPlayProvider), isFalse);
      expect(await keyValues.read('next_episode_autoplay_enabled'), 'false');

      await notifier.set(true);
      expect(container.read(nextEpisodeAutoPlayProvider), isTrue);
      expect(await keyValues.read('next_episode_autoplay_enabled'), 'true');
    });
  });
}
