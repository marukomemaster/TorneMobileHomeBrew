/// Auto record rules screen (user-fork addition):
/// the standing rules in priority order, the manual
/// check, the newest check's stored result and the
/// check log. See auto_record_policy.dart for what a
/// rule means and app/auto_record_providers.dart for
/// the check itself.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/auto_pick_providers.dart';
import '../app/auto_record_providers.dart';
import '../app/bs_epg_providers.dart';
import '../app/cs_epg_providers.dart';
import '../app/state.dart';
import '../core/core.dart';
import 'auto_record_policy.dart';
import 'epg_genre.dart';
import 'epg_search.dart';
import 'format.dart';
import 'ranking_screen.dart';
import 'tv_focus.dart';
import 'widgets.dart';

class AutoRecordScreen extends ConsumerStatefulWidget {
  const AutoRecordScreen({super.key});

  @override
  ConsumerState<AutoRecordScreen> createState() => _AutoRecordScreenState();
}

class _AutoRecordScreenState extends ConsumerState<AutoRecordScreen> {
  bool _checking = false;

  Future<void> _runCheck() async {
    setState(() => _checking = true);
    final summary = await ref.read(autoRecordCheckerProvider).run();
    if (!mounted) return;
    setState(() => _checking = false);
    showSnack(
      context,
      summary.didAnything
          ? 'チェック完了：予約 ${summary.reserved} 件・'
                '競合で見送り ${summary.conflicts} 件・'
                'エラー ${summary.errors} 件'
                '${summary.auto > 0 ? '・自動 ${summary.auto} 件' : ''}'
          : 'チェック完了：新しい予約はありませんでした',
    );
  }

  void _openEditor([AutoRecordRule? rule]) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AutoRecordRuleEditScreen(rule: rule),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rules = ref.watch(autoRecordRulesProvider);
    final log = ref.watch(autoRecordLogProvider);
    final lastResult = ref.watch(autoRecordLastResultProvider);
    final autoSettings = ref.watch(autoPickSettingsProvider);
    final autoSettingsNotifier = ref.read(autoPickSettingsProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        title: const Text('おまかせ録画'),
        actions: [
          IconButton(
            tooltip: 'ルールを追加',
            icon: const Icon(Icons.add),
            onPressed: () => _openEditor(),
          ),
        ],
      ),
      body: ListView(
        children: [
          // TV: the intro text and the last log entry hold
          // focus (TvFocusAnchor) so D-pad traversal can
          // scroll this list to both ends — everything
          // between them is buttons and tiles, but the head
          // and the tail are display-only (plan 123's rule).
          const TvFocusAnchor(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Text(
                '条件に合う番組を、アプリ起動時と「今すぐチェック」で自動予約します。'
                '上にあるルールほど優先で、時間の重なる番組は先に予約された方が残ります。'
                'すでに始まった番組は対象外です。',
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: FilledButton.icon(
              onPressed: _checking ? null : _runCheck,
              icon: _checking
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search),
              label: const Text('今すぐチェック'),
            ),
          ),
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              '前回のチェック結果',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (lastResult == null)
            const TvFocusAnchor(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('まだチェック結果はありません。'),
              ),
            )
          else
            ListTile(
              title: Text(
                '${formatDateTimeWithWeekdayJst(lastResult.checkedAt)} のチェック',
              ),
              subtitle: Text(
                '予約 ${lastResult.reserved} 件'
                ' ・ 競合で見送り ${lastResult.conflictTotal} 件'
                '${lastResult.alreadyReserved > 0 ? ' ・ すでに予約済み ${lastResult.alreadyReserved} 件' : ''}'
                '${lastResult.otherUnitReserved > 0 ? ' ・ もう1台で予約済み ${lastResult.otherUnitReserved} 件' : ''}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) =>
                      AutoRecordCheckResultScreen(result: lastResult),
                ),
              ),
            ),
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'ルール（上が優先）',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (rules.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('ルールはまだありません。右上の＋から追加してください。'),
            )
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: rules.length,
              onReorderItem: (oldIndex, newIndex) => ref
                  .read(autoRecordRulesProvider.notifier)
                  .reorder(oldIndex, newIndex),
              itemBuilder: (context, index) {
                final rule = rules[index];
                return ListTile(
                  key: ValueKey(rule.id),
                  title: Text(autoRecordRuleText(rule)),
                  subtitle: Text('${index + 1} 番目の優先度'),
                  trailing: Switch(
                    value: rule.enabled,
                    onChanged: (value) => ref
                        .read(autoRecordRulesProvider.notifier)
                        .setEnabled(rule.id, value),
                  ),
                  onTap: () => _openEditor(rule),
                );
              },
            ),
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'おまかせ自動録画',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          SwitchListTile(
            title: const Text('自動録画を使う'),
            subtitle: const Text(
              'ルールに無い番組も、よく録るジャンルやチャンネルの傾向から、'
              '空いている時間に自動で録画します。ルールと手動の予約が常に優先で、'
              '自動で録った番組は勝手に消しません。',
            ),
            value: autoSettings.enabled,
            onChanged: autoSettingsNotifier.setEnabled,
          ),
          ListTile(
            title: const Text('空き容量の下限'),
            subtitle: const Text('空きがこれを下回ったら自動録画しません'),
            trailing: DropdownButton<int>(
              value: autoSettings.minFreeGb,
              items: [
                for (final gb in const [5, 10, 20, 50, 100])
                  DropdownMenuItem<int>(value: gb, child: Text('$gb GB')),
              ],
              onChanged: (value) {
                if (value != null) autoSettingsNotifier.setMinFreeGb(value);
              },
            ),
          ),
          ListTile(
            title: const Text('1回のチェックで録る上限'),
            trailing: DropdownButton<int>(
              value: autoSettings.maxPerCheck,
              items: [
                for (final count in const [1, 2, 3, 5, 10])
                  DropdownMenuItem<int>(value: count, child: Text('$count 件')),
              ],
              onChanged: (value) {
                if (value != null) autoSettingsNotifier.setMaxPerCheck(value);
              },
            ),
          ),
          ListTile(
            title: const Text('ランキングを見る'),
            subtitle: const Text('よく録る傾向 ・ おすすめ番組 ・ 自動録画の候補'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const RankingScreen()),
            ),
          ),
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'チェック履歴',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (log.isEmpty)
            const TvFocusAnchor(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('まだ履歴はありません。'),
              ),
            )
          else
            // TV: the log rows are display-only, so each
            // one is a TvFocusAnchor traversal stop — a
            // lazily built list only builds what traversal
            // has scrolled into view, so the rows
            // themselves must carry focus for the D-pad to
            // walk the list to its end.
            for (final entry in log) TvFocusAnchor(child: _logTile(entry)),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  /// One check-log row: what one check did with one
  /// programme, in words.
  Widget _logTile(AutoRecordLogEntry entry) {
    return ListTile(
      leading: Icon(switch (entry.kind) {
        AutoRecordLogKind.reserved => Icons.check_circle_outline,
        AutoRecordLogKind.conflict => Icons.event_busy,
        AutoRecordLogKind.error => Icons.error_outline,
        AutoRecordLogKind.ruleDisabled => Icons.do_not_disturb_on_outlined,
        AutoRecordLogKind.auto => Icons.auto_awesome,
      }),
      title: Text(
        entry.title.isEmpty ? '（タイトルなし）' : entry.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${switch (entry.kind) {
          AutoRecordLogKind.reserved => '予約しました',
          AutoRecordLogKind.conflict => '競合で見送り',
          AutoRecordLogKind.error => 'エラー',
          AutoRecordLogKind.ruleDisabled => '1回だけのためルールを無効化',
          AutoRecordLogKind.auto => '自動で予約しました',
        }}'
        ' ・ ${entry.channelName}'
        ' ・ ${formatDateTimeWithWeekdayJst(entry.start)}'
        '${entry.ruleText.isEmpty ? '' : ' ・ ${entry.ruleText}'}',
      ),
    );
  }
}

/// One check's stored outcome in full (owner request
/// 2026-12-03): the tallies, and every programme the
/// check left unrecorded over a conflict, shown with
/// the reservation it clashed with. The pair is the
/// point — "the tuner was taken" is only half the
/// answer without "by what". The duplicates are
/// counts here, as they are in the result: they lost
/// the tuner to nothing, the programme is simply held
/// already, by this unit or by the other one.
class AutoRecordCheckResultScreen extends StatelessWidget {
  const AutoRecordCheckResultScreen({super.key, required this.result});

  final AutoRecordCheckResult result;

  @override
  Widget build(BuildContext context) {
    final titleStyle = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(title: const Text('チェック結果')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              '${formatDateTimeWithWeekdayJst(result.checkedAt)} のチェック',
              style: titleStyle,
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              '予約できた番組：${result.reserved} 件'
              '${result.auto > 0 ? '\n自動で予約した番組：${result.auto} 件' : ''}'
              '${result.alreadyReserved > 0 ? '\nすでに予約済みで見送り：${result.alreadyReserved} 件' : ''}'
              '${result.otherUnitReserved > 0 ? '\nもう1台の nasne で予約済みのため見送り：${result.otherUnitReserved} 件' : ''}'
              '${result.errors > 0 ? '\nエラー：${result.errors} 件' : ''}',
            ),
          ),
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('競合で見送った番組（${result.conflictTotal} 件）', style: titleStyle),
          ),
          if (result.conflictTotal == 0)
            const TvFocusAnchor(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('競合で見送った番組はありませんでした。'),
              ),
            )
          else ...[
            for (final item in result.conflicts)
              TvFocusAnchor(child: _conflictTile(item)),
            if (result.conflictsFolded > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  'ほか ${result.conflictsFolded} 件（表示は先頭 ${result.conflicts.length} 件まで）',
                ),
              ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  /// One conflict: the programme left unrecorded, then
  /// the reservation that held the tuner, then the
  /// unit and the rule that had claimed the programme.
  /// Display only, so on the TV variant it is a focus
  /// anchor like the rules screen's log rows (see
  /// TvFocusAnchor).
  Widget _conflictTile(AutoRecordCheckConflict item) {
    return ListTile(
      leading: const Icon(Icons.event_busy),
      title: Text(
        item.title.isEmpty ? '（タイトルなし）' : item.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${item.channelName}'
        ' ・ ${formatDateTimeWithWeekdayJst(item.start)}'
        ' 〜 ${formatTimeJst(item.end)}\n'
        '競合：${item.opponentTitle.isEmpty ? '（タイトルなし）' : item.opponentTitle}'
        '（${formatDateTimeWithWeekdayJst(item.opponentStart)}'
        ' 〜 ${formatTimeJst(item.opponentEnd)}）\n'
        '${item.regName} ・ ${item.ruleText}',
      ),
      isThreeLine: true,
    );
  }
}

/// One rule's editor: the positive conditions (a
/// keyword, a genre, or both), the refinements on
/// top of them (one channel, exclusion keywords, a
/// time-of-day window, a weekday set), the repeat
/// mode and the recording quality. Under the form, a
/// preview lists the programmes the conditions as
/// edited match in the held guide, judged by the
/// check's own match (see
/// [autoRecordRulePreviewMatches]), so what a rule
/// would record is visible before it is saved.
/// Saving an existing rule keeps its place in the
/// priority order; deleting removes it outright
/// (reservations it already made stay — they are the
/// unit's, not the rule's).
class AutoRecordRuleEditScreen extends ConsumerStatefulWidget {
  const AutoRecordRuleEditScreen({
    super.key,
    this.rule,
    this.initialKeyword = '',
    this.initialGenreLevel1,
  });

  /// The rule being edited; null when adding.
  final AutoRecordRule? rule;

  /// The keyword a new rule starts with, carried in
  /// from elsewhere (the programme search's handover,
  /// see epg_search_screen.dart); ignored when
  /// editing, where [rule] wins.
  final String initialKeyword;

  /// The genre a new rule starts with, carried in
  /// the same way; ignored when editing.
  final int? initialGenreLevel1;

  @override
  ConsumerState<AutoRecordRuleEditScreen> createState() =>
      _AutoRecordRuleEditScreenState();
}

class _AutoRecordRuleEditScreenState
    extends ConsumerState<AutoRecordRuleEditScreen> {
  late final TextEditingController _keyword = TextEditingController(
    text: widget.rule?.keyword ?? widget.initialKeyword,
  );
  late final TextEditingController _exclude = TextEditingController(
    text: widget.rule?.excludeKeywords.join('、') ?? '',
  );
  late int? _genre = widget.rule?.genreLevel1 ?? widget.initialGenreLevel1;
  late AutoRecordChannel? _channel = widget.rule?.channel;
  late bool _onceOnly = widget.rule?.onceOnly ?? false;
  late int? _qualityMode = widget.rule?.qualityMode;
  late int? _startMinute = widget.rule?.startMinuteOfDay;
  late int? _endMinute = widget.rule?.endMinuteOfDay;
  late final Set<int> _weekdays = {...(widget.rule?.weekdays ?? const <int>{})};

  /// The keyword and exclusion texts the match
  /// preview is computed from: the fields' contents,
  /// applied once typing settles — the search
  /// screen's debounce, for the same reason (a burst
  /// of keystrokes runs one pass over the whole
  /// guide, not one per character). Saving reads the
  /// controllers themselves, never these, so a save
  /// inside the debounce window still saves what is
  /// typed.
  late String _appliedKeyword = _keyword.text;
  late String _appliedExcludeText = _exclude.text;
  Timer? _previewDebounce;

  /// The last preview computed, and the inputs it was
  /// computed from: the guide scan is the editor's one
  /// expensive pass, and a rebuild that changes
  /// nothing it reads reuses it (see
  /// [_previewMatchesFor]).
  List<EpgSearchHit>? _previewCache;
  String? _previewCacheKey;

  @override
  void initState() {
    super.initState();
    _keyword.addListener(_onPreviewTextChanged);
    _exclude.addListener(_onPreviewTextChanged);
  }

  @override
  void dispose() {
    _previewDebounce?.cancel();
    _keyword.dispose();
    _exclude.dispose();
    super.dispose();
  }

  void _onPreviewTextChanged() {
    _previewDebounce?.cancel();
    _previewDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        _appliedKeyword = _keyword.text;
        _appliedExcludeText = _exclude.text;
      });
    });
  }

  /// The channels the editor can offer: every service
  /// of every registered unit's three guides, merged
  /// by service triple, in band / channel-number
  /// order. Guides that have not landed yet simply
  /// contribute nothing yet.
  List<AutoRecordChannel> _guideChannels() {
    final registrations =
        ref.watch(registrationsProvider).value ?? const <RegisteredNasne>[];
    final seen = <(int, int, int), Channel>{};
    for (final reg in registrations) {
      for (final provider in [
        epgGuideProvider(reg),
        bsEpgGuideProvider(reg),
        csEpgGuideProvider(reg),
      ]) {
        final guide = ref.watch(provider).value;
        if (guide == null) continue;
        for (final service in guide.services) {
          final ch = service.channel;
          seen.putIfAbsent((
            ch.networkId,
            ch.transportStreamId,
            ch.serviceId,
          ), () => ch);
        }
      }
    }
    final channels = seen.values.toList()
      ..sort((a, b) {
        final byBand = a.broadcastingType.compareTo(b.broadcastingType);
        if (byBand != 0) return byBand;
        final byNumber = a.channelNumber.compareTo(b.channelNumber);
        return byNumber != 0 ? byNumber : a.serviceId.compareTo(b.serviceId);
      });
    return [
      for (final ch in channels)
        AutoRecordChannel(
          networkId: ch.networkId,
          transportStreamId: ch.transportStreamId,
          serviceId: ch.serviceId,
          name: ch.serviceName,
        ),
    ];
  }

  /// The held guide as search hits — every event of
  /// every registered unit's three guides, the set
  /// the checker plans against — merged across units
  /// by programme identity (see
  /// [autoRecordProgrammeKey]): two units holding the
  /// same guide would otherwise list every programme
  /// twice. [signature] identifies the exact guide
  /// objects the hits came from (the match preview's
  /// cache key reads it); [loaded] is false while no
  /// guide has landed at all.
  ({List<EpgSearchHit> hits, bool loaded, String signature}) _guideHits() {
    final registrations =
        ref.watch(registrationsProvider).value ?? const <RegisteredNasne>[];
    final seen = <String>{};
    final hits = <EpgSearchHit>[];
    var loaded = false;
    final signature = StringBuffer();
    for (final reg in registrations) {
      for (final provider in [
        epgGuideProvider(reg),
        bsEpgGuideProvider(reg),
        csEpgGuideProvider(reg),
      ]) {
        final guide = ref.watch(provider).value;
        signature.write(guide == null ? '-' : identityHashCode(guide));
        signature.write(';');
        if (guide == null) continue;
        loaded = true;
        for (final service in guide.services) {
          for (final event in service.events) {
            final key = autoRecordProgrammeKey(
              broadcastingType: service.channel.broadcastingType,
              serviceId: service.channel.serviceId,
              start: event.start,
            );
            if (seen.add(key)) {
              hits.add(EpgSearchHit(service: service, event: event));
            }
          }
        }
      }
    }
    return (hits: hits, loaded: loaded, signature: signature.toString());
  }

  /// The exclusion field's contents as a keyword
  /// list: split on 、, commas and newlines, trimmed,
  /// blanks and repeats dropped.
  List<String> _excludeList() => _excludeListOf(_exclude.text);

  /// [text] as an exclusion keyword list (see
  /// [_excludeList]).
  List<String> _excludeListOf(String text) {
    final out = <String>[];
    for (final part in text.split(RegExp(r'[、,\n]'))) {
      final word = part.trim();
      if (word.isNotEmpty && !out.contains(word)) out.add(word);
    }
    return out;
  }

  /// One rule from the form's selection fields
  /// (genre, channel, time-of-day window, weekdays,
  /// repeat mode, quality), with the texts the caller
  /// passes: the save path passes the fields as
  /// typed, the match preview the texts as applied
  /// (see [_draftRule]).
  AutoRecordRule _ruleFromFields({
    required String id,
    required bool enabled,
    required String keyword,
    required List<String> excludeKeywords,
  }) => AutoRecordRule(
    id: id,
    keyword: keyword,
    genreLevel1: _genre,
    channel: _channel,
    excludeKeywords: excludeKeywords,
    startMinuteOfDay: _startMinute,
    endMinuteOfDay: _endMinute,
    weekdays: _weekdays,
    onceOnly: _onceOnly,
    qualityMode: _qualityMode,
    enabled: enabled,
  );

  /// The rule as the match preview judges it: the
  /// form's contents with the texts as last applied
  /// (see [_appliedKeyword]). The id and the enabled
  /// flag carry no meaning for matching — the preview
  /// shows what the conditions claim, on or off — and
  /// the time-of-day bounds pass through as picked,
  /// so a half-picked window reads exactly as the
  /// stored form would (no window until both bounds
  /// are set; see [AutoRecordRule.hasTimeRange]).
  AutoRecordRule _draftRule() => _ruleFromFields(
    id: widget.rule?.id ?? 'preview',
    enabled: true,
    keyword: _appliedKeyword.trim(),
    excludeKeywords: _excludeListOf(_appliedExcludeText),
  );

  /// The draft rule's matches over the held guide,
  /// cached on everything the computation reads: the
  /// applied texts, the selection fields, the guide
  /// objects' identity and the minute — a rebuild
  /// that changes none of them reuses the last pass
  /// instead of rescanning the whole guide.
  List<EpgSearchHit> _previewMatchesFor(
    AutoRecordRule draft,
    ({List<EpgSearchHit> hits, bool loaded, String signature}) guide,
  ) {
    final now = DateTime.now();
    final channel = draft.channel;
    final key = [
      draft.keyword,
      draft.excludeKeywords.join('、'),
      draft.genreLevel1,
      channel == null
          ? '-'
          : '${channel.networkId}/${channel.transportStreamId}'
                '/${channel.serviceId}',
      draft.startMinuteOfDay,
      draft.endMinuteOfDay,
      (draft.weekdays.toList()..sort()).join(','),
      guide.signature,
      now.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute,
    ].join('|');
    final cached = _previewCache;
    if (cached != null && _previewCacheKey == key) return cached;
    final matches = autoRecordRulePreviewMatches(
      rule: draft,
      hits: guide.hits,
      now: now,
    );
    _previewCache = matches;
    _previewCacheKey = key;
    return matches;
  }

  Future<void> _pickTime({required bool start}) async {
    final current = start ? _startMinute : _endMinute;
    final picked = await showTimePicker(
      context: context,
      initialTime: current == null
          ? const TimeOfDay(hour: 19, minute: 0)
          : TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _startMinute = picked.hour * 60 + picked.minute;
      } else {
        _endMinute = picked.hour * 60 + picked.minute;
      }
    });
  }

  Future<void> _save() async {
    final keyword = _keyword.text.trim();
    if (keyword.isEmpty && _genre == null) {
      showSnack(context, 'キーワードかジャンルのどちらかを入力してください');
      return;
    }
    if ((_startMinute == null) != (_endMinute == null)) {
      showSnack(context, '時間帯は開始と終了の両方を選んでください');
      return;
    }
    if (_startMinute != null && _startMinute == _endMinute) {
      showSnack(context, '時間帯の開始と終了が同じ時刻です');
      return;
    }
    final notifier = ref.read(autoRecordRulesProvider.notifier);
    final existing = widget.rule;
    AutoRecordRule build(String id, bool enabled) => _ruleFromFields(
      id: id,
      enabled: enabled,
      keyword: keyword,
      excludeKeywords: _excludeList(),
    );
    if (existing == null) {
      await notifier.add(
        build(DateTime.now().microsecondsSinceEpoch.toString(), true),
      );
    } else {
      await notifier.update(build(existing.id, existing.enabled));
    }
    if (mounted) Navigator.pop(context);
  }

  /// How many matches the preview lists before it
  /// folds the rest into a count: the editor is a
  /// form, not a results screen — enough rows to see
  /// the conditions bite, not the whole guide.
  static const _previewRowCap = 20;

  /// The match preview section, under the form: the
  /// programmes the conditions as currently edited
  /// match in the held guide, judged by the check's
  /// own match (see [autoRecordRulePreviewMatches]).
  /// The texts follow typing with the debounce (see
  /// [_appliedKeyword]); every other condition
  /// applies the moment it changes.
  Widget _previewSection(BuildContext context) {
    final draft = _draftRule();
    final Widget body;
    var countLabel = '';
    if (!draft.isConfigured) {
      body = const Text('キーワードかジャンルを入力すると、番組表から合う番組をここに表示します。');
    } else {
      final guide = _guideHits();
      if (!guide.loaded) {
        body = const Text('番組表を読み込み中です。');
      } else {
        final matches = _previewMatchesFor(draft, guide);
        if (matches.isEmpty) {
          body = const Text('条件に合う番組は見つかりませんでした。');
        } else {
          countLabel = '${matches.length} 件';
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final hit in matches.take(_previewRowCap))
                TvFocusAnchor(child: _previewRow(hit)),
              if (matches.length > _previewRowCap)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('ほか ${matches.length - _previewRowCap} 件'),
                ),
            ],
          );
        }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'この条件に合う番組',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (countLabel.isNotEmpty) Text(countLabel),
          ],
        ),
        const SizedBox(height: 8),
        body,
      ],
    );
  }

  /// One preview row: the search results' row shape —
  /// the title over the channel name and the
  /// start–end times. Display only, so on the TV
  /// variant it is a focus anchor like the rules
  /// screen's log rows (see TvFocusAnchor).
  Widget _previewRow(EpgSearchHit hit) {
    final event = hit.event;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        event.title ?? '番組情報なし',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${hit.channelName}\n'
        '${formatDateTimeWithWeekdayJst(event.start)} 〜 '
        '${formatTimeJst(event.end)}',
      ),
      isThreeLine: true,
    );
  }

  Future<void> _delete() async {
    await ref.read(autoRecordRulesProvider.notifier).remove(widget.rule!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.rule != null;
    final channelOptions = _guideChannels();
    // The rule's own channel stays selectable even
    // when the guides no longer list it.
    if (_channel != null && !channelOptions.contains(_channel)) {
      channelOptions.insert(0, _channel!);
    }
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'ルールを編集' : 'ルールを追加')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // AppTextField, not a plain TextField: on the TV
          // variant a plain field opens the software
          // keyboard on focus and traps the remote (plan
          // 123) — the shell opens its edit dialog on OK
          // instead. Every other form in the app already
          // goes through it.
          AppTextField(
            controller: _keyword,
            decoration: const InputDecoration(
              labelText: 'キーワード',
              hintText: '例：タイトルや概要に含まれる言葉',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int?>(
            initialValue: _genre,
            decoration: const InputDecoration(
              labelText: 'ジャンル',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('指定なし')),
              for (final value in epgGenreLevel1Values)
                DropdownMenuItem<int?>(
                  value: value,
                  child: Text(epgGenreLabel(value)!),
                ),
            ],
            onChanged: (value) => setState(() => _genre = value),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<AutoRecordChannel?>(
            initialValue: _channel,
            decoration: const InputDecoration(
              labelText: 'チャンネル',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem<AutoRecordChannel?>(
                value: null,
                child: Text('指定なし'),
              ),
              for (final option in channelOptions)
                DropdownMenuItem<AutoRecordChannel?>(
                  value: option,
                  child: Text(option.name),
                ),
            ],
            onChanged: (value) => setState(() => _channel = value),
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _exclude,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: '除外キーワード',
              hintText: '例：再放送、総集編',
              helperText: '「、」で区切って複数指定できます',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          InputDecorator(
            decoration: const InputDecoration(
              labelText: '時間帯（番組の開始時刻）',
              border: OutlineInputBorder(),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickTime(start: true),
                    child: Text(
                      _startMinute == null
                          ? '開始：指定なし'
                          : '開始：${_timeLabel(_startMinute!)}',
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('〜'),
                ),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickTime(start: false),
                    child: Text(
                      _endMinute == null
                          ? '終了：指定なし'
                          : '終了：${_timeLabel(_endMinute!)}',
                    ),
                  ),
                ),
                if (_startMinute != null || _endMinute != null)
                  IconButton(
                    tooltip: '時間帯を解除',
                    icon: const Icon(Icons.clear),
                    onPressed: () => setState(() {
                      _startMinute = null;
                      _endMinute = null;
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          InputDecorator(
            decoration: const InputDecoration(
              labelText: '曜日（番組の開始曜日）',
              border: OutlineInputBorder(),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var day = 1; day <= 7; day++)
                  FilterChip(
                    label: Text('月火水木金土日'[day - 1]),
                    selected: _weekdays.contains(day),
                    onSelected: (value) => setState(() {
                      if (value) {
                        _weekdays.add(day);
                      } else {
                        _weekdays.remove(day);
                      }
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<bool>(
            initialValue: _onceOnly,
            decoration: const InputDecoration(
              labelText: '繰り返し',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem<bool>(value: false, child: Text('毎週録画')),
              DropdownMenuItem<bool>(value: true, child: Text('1回だけ')),
            ],
            onChanged: (value) => setState(() => _onceOnly = value ?? false),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int?>(
            initialValue: _qualityMode,
            decoration: const InputDecoration(
              labelText: '画質モード',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('指定なし')),
              for (final mode in const [100, 230])
                DropdownMenuItem<int?>(
                  value: mode,
                  child: Text(qualityModeLabel(mode)),
                ),
            ],
            onChanged: (value) => setState(() => _qualityMode = value),
          ),
          const Divider(height: 32),
          _previewSection(context),
          const SizedBox(height: 16),
          const Text(
            'キーワードとジャンルの両方を指定すると、両方に合う番組だけが対象になります。'
            'チャンネル・曜日・時間帯も同じく、すべてに合う番組だけが対象です。'
            '曜日を何も選ばないときは、毎日が対象です。'
            '除外キーワードを含む番組は、条件に合っても録画しません。'
            '時間帯は開始時刻ちょうどを含み、終了時刻ちょうどは含みません。'
            '「1回だけ」は、予約できたら自動でルールを無効にします。'
            '画質モードを指定しないときは DR で録画します。'
            '「この条件に合う番組」は、いまの条件に合う放送予定（始まっていない番組）を'
            '表示します。すでに予約がある番組や、他のルール・予約と時間が重なる番組は、'
            '実際のチェックで見送られることがあります。',
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _save, child: const Text('保存')),
          if (editing) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _delete, child: const Text('このルールを削除')),
          ],
        ],
      ),
    );
  }

  /// A minute-of-day as `H:MM`, for the time pickers.
  String _timeLabel(int minute) =>
      '${minute ~/ 60}:${(minute % 60).toString().padLeft(2, '0')}';
}
