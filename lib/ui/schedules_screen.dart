/// Schedules screen (plan 5.6 item 2): the reservation list in
/// chronological order, with create / edit / delete and conflict
/// warnings (via the form). On wide layouts the detail opens in a
/// second pane; on narrow layouts it is a pushed page (plan 12.7).
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/bs_epg_providers.dart';
import '../app/cs_epg_providers.dart';
import '../app/providers.dart';
import '../app/auto_pick_providers.dart';
import '../app/state.dart';
import '../core/core.dart';
import 'error_messages.dart';
import 'auto_record_policy.dart';
import 'format.dart';
import 'schedule_form.dart';
import 'torne_style_policy.dart';
import 'tv_focus.dart';
import 'widgets.dart';

/// Width at or above which list and detail sit side by side.
const double twoPaneBreakpoint = 1000;

class SchedulesScreen extends ConsumerStatefulWidget {
  const SchedulesScreen({super.key});

  @override
  ConsumerState<SchedulesScreen> createState() => _SchedulesScreenState();
}

class _SchedulesScreenState extends ConsumerState<SchedulesScreen> {
  String? _selectedId;

  @override
  Widget build(BuildContext context) {
    final reg = ref.watch(selectedRegistrationProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('予約'),
        actions: [
          if (reg != null)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: '更新',
              onPressed: () => ref.invalidate(schedulesProvider(reg)),
            ),
        ],
      ),
      floatingActionButton: reg == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => ScheduleFormPage.create(reg)),
              ),
              icon: const Icon(Icons.add),
              label: const Text('新規予約'),
            ),
      body: reg == null
          ? NoDeviceView(
              onRegister: () =>
                  ref.read(tabIndexProvider.notifier).select(AppTabs.settings),
            )
          : _ScheduleList(
              reg: reg,
              selectedId: _selectedId,
              onSelect: (schedule, twoPane) {
                if (twoPane) {
                  setState(() => _selectedId = schedule.id);
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          ScheduleDetailPage(reg: reg, scheduleId: schedule.id),
                    ),
                  );
                }
              },
            ),
    );
  }
}

/// Whether [schedule] is one the auto pick made:
/// its programme key is in the mark store for [reg]
/// (see AutoPickMarksNotifier). Display only — a
/// marked reservation is the viewer's to keep or
/// delete like any other.
bool isAutoPickedSchedule(
  WidgetRef ref,
  RegisteredNasne reg,
  RecordSchedule schedule,
) {
  final marks = ref.watch(autoPickMarksProvider);
  return (marks[reg.host] ?? const <String>{}).contains(
    autoRecordProgrammeKey(
      broadcastingType: schedule.channel.broadcastingType,
      serviceId: schedule.channel.serviceId,
      start: schedule.start,
    ),
  );
}

/// The reservation delete flow, shared by the detail
/// view's delete button and the list row's menu key
/// (owner request 2026-11-29): confirm first — a
/// reservation is the unit's promise to record — then
/// delete on the unit, refresh the list, and say so. A
/// refusal from the unit is explained and nothing else
/// happens. [onDeleted] and [popAfter] are the detail
/// view's own endings (its host clears the pane; its
/// pushed page goes back to the list); the list row
/// passes neither.
Future<void> deleteScheduleWithConfirmation({
  required BuildContext context,
  required WidgetRef ref,
  required RegisteredNasne reg,
  required RecordSchedule schedule,
  VoidCallback? onDeleted,
  bool popAfter = false,
}) async {
  final ok = await confirmDialog(
    context,
    title: '予約を削除',
    message: '${formatDateTimeWithWeekdayJst(schedule.start)} の予約を削除しますか？',
  );
  if (!ok) return;
  try {
    await ref
        .read(deviceServicesProvider(reg))
        .schedules
        .deleteSchedule(schedule.id);
  } on NasneError catch (e) {
    if (context.mounted) showSnack(context, userMessageForError(e));
    return;
  }
  ref.invalidate(schedulesProvider(reg));
  onDeleted?.call();
  if (context.mounted) {
    showSnack(context, '予約を削除しました');
    if (popAfter && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }
}

/// The channel a reservation's [ScheduleChannel] refers
/// to, matched on broadcasting type and service — the
/// torne rows' source for the channel number.
Channel? _channelFor(List<Channel> channels, ScheduleChannel sc) {
  for (final c in channels) {
    if (c.broadcastingType == sc.broadcastingType &&
        c.serviceId == sc.serviceId) {
      return c;
    }
  }
  return null;
}

/// The station logo bytes for a reservation's channel, from
/// the band's logo map. Every band's logos come from the
/// unit the same way (CS measured 2026-12-02, see
/// cs_epg_providers.dart); a band whose map has no logo
/// for the channel leaves the row leading with its number.
List<int>? _logoFor(
  ScheduleChannel sc,
  Map<int, List<int>> terrestrialLogos,
  Map<int, List<int>> bsLogos,
  Map<int, List<int>> csLogos,
) {
  return switch (sc.broadcastingType) {
    bsBroadcastingType => bsLogos[sc.serviceId],
    csBroadcastingType => csLogos[sc.serviceId],
    _ => terrestrialLogos[sc.serviceId],
  };
}

/// The torne row's leading: the station logo when the band
/// provides one, else the channel number, else the classic
/// icon.
Widget _torneScheduleLeading({
  required Channel? channel,
  required List<int>? logoBytes,
}) {
  if (logoBytes != null) {
    return Image.memory(
      Uint8List.fromList(logoBytes),
      height: 24,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => const Icon(Icons.event_note_outlined),
    );
  }
  if (channel?.channelNumber != null) {
    return Text(
      '${channel!.channelNumber}',
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
    );
  }
  return const Icon(Icons.event_note_outlined);
}

/// The classic row's leading: the station logo when the
/// band provides one, else the classic icon. The logo
/// paints on every variant (owner report 2026-12-03);
/// the torne leading's number fallback does not carry
/// over — the classic rows never showed a number.
Widget _classicScheduleLeading({required List<int>? logoBytes}) {
  if (logoBytes != null) {
    return Image.memory(
      Uint8List.fromList(logoBytes),
      height: 24,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => const Icon(Icons.event_note_outlined),
    );
  }
  return const Icon(Icons.event_note_outlined);
}

/// The torne row's title line: the channel number ahead of
/// the programme title (the channel name when the
/// reservation carries no title of its own).
String _torneScheduleTitle(
  RecordSchedule s,
  Channel? channel,
  List<Channel> channels,
) {
  final name = s.title ?? channelDisplayName(channels, s.channel);
  final number = channel?.channelNumber;
  return number == null ? name : '$number $name';
}

/// The torne row's second line: the channel (when the
/// title line carries a programme title), the date and the
/// start–end span, and the auto-record mark. The quality is
/// not here — it rides as the row's badge (see
/// _QualityChip).
String _torneScheduleSubtitle(
  WidgetRef ref,
  RegisteredNasne reg,
  RecordSchedule s,
  List<Channel> channels,
) {
  final parts = <String>[
    if (s.title != null) channelDisplayName(channels, s.channel),
    '${formatDateTimeWithWeekdayJst(s.start)}〜${formatTimeJst(s.end)}',
    '(${formatDurationSeconds(s.durationSeconds)})',
  ];
  return parts.join(' ') +
      (isAutoPickedSchedule(ref, reg, s) ? ' ・ 自動' : '');
}

/// The torne row's quality badge: the DR / 3倍 label in a
/// bordered chip at the row's right edge — the official
/// list's film-frame badge, approximated with a frame and
/// the same label (the label itself is the measured one,
/// qualityModeLabel).
class _QualityChip extends StatelessWidget {
  const _QualityChip({required this.mode});

  final int mode;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: TornePalette.labelGrey),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        qualityModeLabel(mode),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: TornePalette.slate,
        ),
      ),
    );
  }
}

/// A text held to exactly [lines] lines of height: the
/// visible text is capped at [lines] with an ellipsis, and
/// an invisible stack of blank lines reserves the full
/// height when the text is shorter, so the slot's height
/// never depends on its content (see torneScheduleTitleLines
/// for why the torne reservation rows want this). Both
/// texts take the ambient style — inside a tile, the
/// title/subtitle style — so their line heights agree by
/// construction.
class _FixedLinesText extends StatelessWidget {
  const _FixedLinesText({required this.text, required this.lines});

  final String text;
  final int lines;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ExcludeSemantics(
          child: Text(
            '\n' * (lines - 1),
            maxLines: lines,
            style: const TextStyle(color: Colors.transparent),
          ),
        ),
        Text(text, maxLines: lines, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

class _ScheduleList extends ConsumerWidget {
  const _ScheduleList({
    required this.reg,
    required this.selectedId,
    required this.onSelect,
  });

  final RegisteredNasne reg;
  final String? selectedId;
  final void Function(RecordSchedule schedule, bool twoPane) onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final schedules = ref.watch(schedulesProvider(reg));
    final terrestrial =
        ref.watch(channelsProvider(reg)).value ?? const <Channel>[];
    final needsBs =
        schedules.value?.any(
          (s) => s.channel.broadcastingType == bsBroadcastingType,
        ) ??
        false;
    final bs = needsBs
        ? (ref.watch(bsChannelsProvider(reg)).value ?? const <Channel>[])
        : const <Channel>[];
    final needsCs =
        schedules.value?.any(
          (s) => s.channel.broadcastingType == csBroadcastingType,
        ) ??
        false;
    final cs = needsCs
        ? (ref.watch(csChannelsProvider(reg)).value ?? const <Channel>[])
        : const <Channel>[];
    final channels = [...terrestrial, ...bs, ...cs];
    // The rows read the station logos: every band's come
    // from the unit the same way (CS measured
    // 2026-12-02). The logos are fetched on every
    // variant, not only under the torne style (owner
    // report 2026-12-03): the classic rows lead with the
    // logo too, though the number stays torne-only —
    // the classic rows never carried one.
    final torne = ref.watch(torneStyleProvider);
    final terrestrialLogos =
        ref.watch(channelLogosProvider(reg)).value ?? const <int, List<int>>{};
    final bsLogos = needsBs
        ? (ref.watch(bsChannelLogosProvider(reg)).value ??
              const <int, List<int>>{})
        : const <int, List<int>>{};
    final csLogos = needsCs
        ? (ref.watch(csChannelLogosProvider(reg)).value ??
              const <int, List<int>>{})
        : const <int, List<int>>{};
    final section = asyncSection(schedules, (list) {
      if (list.isEmpty) {
        return const Center(child: Text('予約はありません'));
      }
      return LayoutBuilder(
        builder: (context, constraints) {
          // One width decides both the layout and the tap
          // behaviour: the width this list actually gets. Reading
          // the MediaQuery window width for the tap instead left
          // a band (window >= breakpoint, list < breakpoint, e.g.
          // a 1024-wide iPad in landscape past the shell's rail)
          // where a tap updated only the selection and opened
          // nothing. See titles_screen.dart for the full note.
          final twoPane = constraints.maxWidth >= twoPaneBreakpoint;
          final listView = ListView.builder(
            itemCount: list.length,
            itemBuilder: (context, i) {
              final s = list[i];
              // The remote's menu key (owner request
              // 2026-11-29): while this row holds the
              // focus, the key runs the shared confirmed
              // delete below — the list has no long-press
              // menu to open, so the confirmation is the
              // menu key's whole interface here. The Fire
              // TV remote's menu (≡) button is Android's
              // KEYCODE_MENU, which Flutter delivers as
              // LogicalKeyboardKey.contextMenu; the
              // handler rides a focus wrapper around the
              // row and sees only keys the row's own focus
              // subtree did not claim, so it acts exactly
              // when this row is the focused one. Whether
              // the key truly arrives as contextMenu on
              // the unit is a real-device check still
              // outstanding (see the titles list's note).
              final channel = torne
                  ? _channelFor(channels, s.channel)
                  : null;
              final logoBytes = _logoFor(
                s.channel,
                terrestrialLogos,
                bsLogos,
                csLogos,
              );
              final tile = ListTile(
                selected: s.id == selectedId,
                leading: torne
                    ? _torneScheduleLeading(
                        channel: channel,
                        logoBytes: logoBytes,
                      )
                    : _classicScheduleLeading(logoBytes: logoBytes),
                // The torne row follows the official list's
                // shape: number + programme title first, then
                // channel, date and span, with the quality as
                // a badge at the right (see _QualityChip).
                // Nothing is dropped — the classic row's date,
                // channel, span, quality and auto mark all
                // still appear, rearranged.
                // The torne row's two text slots are each
                // held to a fixed two lines (see
                // _FixedLinesText), so a long title can no
                // longer stretch its card over its
                // neighbours; the classic row keeps its
                // free-wrapping texts.
                title: torne
                    ? _FixedLinesText(
                        text: _torneScheduleTitle(s, channel, channels),
                        lines: torneScheduleTitleLines,
                      )
                    : Text(
                        '${formatDateTimeWithWeekdayJst(s.start)} '
                        '${channelDisplayName(channels, s.channel)}',
                      ),
                subtitle: torne
                    ? _FixedLinesText(
                        text: _torneScheduleSubtitle(ref, reg, s, channels),
                        lines: torneScheduleSubtitleLines,
                      )
                    : Text(
                        '${formatTimeJst(s.start)}〜${formatTimeJst(s.end)}'
                        ' (${formatDurationSeconds(s.durationSeconds)})'
                        ' 画質 ${qualityModeLabel(s.desiredQualityMode)}'
                        '${s.title != null ? ' ${s.title}' : ''}'
                        '${isAutoPickedSchedule(ref, reg, s) ? ' ・ 自動' : ''}',
                      ),
                trailing: torne
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _QualityChip(mode: s.desiredQualityMode),
                          if (s.priorityFlag != 0)
                            const Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: Icon(Icons.priority_high, size: 18),
                            ),
                        ],
                      )
                    : (s.priorityFlag != 0
                          ? const Icon(Icons.priority_high, size: 18)
                          : null),
                onTap: () => onSelect(s, twoPane),
              );
              // The torne shape: the tile rides on a white
              // rounded card over the pale backdrop. The
              // focus wrapper encloses the card exactly as
              // it enclosed the bare tile, so the menu key
              // behaves as before.
              final Widget content = torne
                  ? Card(
                      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      color: Colors.white,
                      elevation: 1,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(
                          color: TornePalette.cardBorder,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: tile,
                    )
                  : tile;
              return Focus(
                skipTraversal: true,
                onKeyEvent: (node, event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.contextMenu) {
                    unawaited(
                      deleteScheduleWithConfirmation(
                        context: context,
                        ref: ref,
                        reg: reg,
                        schedule: s,
                      ),
                    );
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: content,
              );
            },
          );
          if (!twoPane) return listView;
          RecordSchedule? selected;
          for (final s in list) {
            if (s.id == selectedId) selected = s;
          }
          return Row(
            children: [
              Expanded(flex: 5, child: listView),
              const VerticalDivider(thickness: 1, width: 1),
              Expanded(
                flex: 6,
                child: selected == null
                    ? const Center(child: Text('予約を選択してください'))
                    : ScheduleDetailView(reg: reg, schedule: selected),
              ),
            ],
          );
        },
      );
    }, onRetry: () => ref.invalidate(schedulesProvider(reg)));
    return torne ? TorneBackdrop(child: section) : section;
  }
}

/// Detail page for narrow layouts; resolves the reservation from the
/// list provider so edits are reflected when the form returns.
class ScheduleDetailPage extends ConsumerWidget {
  const ScheduleDetailPage({
    super.key,
    required this.reg,
    required this.scheduleId,
  });

  final RegisteredNasne reg;
  final String scheduleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final schedules = ref.watch(schedulesProvider(reg));
    return Scaffold(
      appBar: AppBar(title: const Text('予約の詳細')),
      body: asyncSection(schedules, (list) {
        for (final s in list) {
          if (s.id == scheduleId) {
            return ScheduleDetailView(reg: reg, schedule: s);
          }
        }
        return const Center(child: Text('予約が見つかりません'));
      }, onRetry: () => ref.invalidate(schedulesProvider(reg))),
    );
  }
}

/// The reservation detail: fields plus edit / time-change / delete
/// actions implementing the plan 12.5 operation semantics.
class ScheduleDetailView extends ConsumerWidget {
  const ScheduleDetailView({
    super.key,
    required this.reg,
    required this.schedule,
    this.onDeleted,
  });

  final RegisteredNasne reg;
  final RecordSchedule schedule;

  /// Called after a successful delete (wide layouts clear the pane).
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = schedule;
    final channels = switch (s.channel.broadcastingType) {
      bsBroadcastingType => ref.watch(bsChannelsProvider(reg)).value,
      csBroadcastingType => ref.watch(csChannelsProvider(reg)).value,
      _ => ref.watch(channelsProvider(reg)).value,
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // TV: the head rows are display-only; the heading block
        // holds focus (TvFocusAnchor) so D-pad traversal can
        // scroll back to the top of the detail (plan 123). The
        // action buttons at the bottom already take focus.
        TvFocusAnchor(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (s.title != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    s.title!,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              FieldRow(
                label: 'チャンネル',
                value: channelDisplayName(channels, s.channel),
              ),
            ],
          ),
        ),
        FieldRow(label: '開始', value: formatDateTimeWithWeekdayJst(s.start)),
        FieldRow(label: '終了', value: formatDateTimeWithWeekdayJst(s.end)),
        FieldRow(label: '長さ', value: formatDurationSeconds(s.durationSeconds)),
        FieldRow(label: '画質モード', value: qualityModeLabel(s.desiredQualityMode)),
        FieldRow(label: '優先フラグ', value: '${s.priorityFlag}'),
        FieldRow(label: '条件 ID', value: s.conditionId),
        if (isAutoPickedSchedule(ref, reg, s))
          const FieldRow(label: '自動録画', value: 'おまかせ自動録画で予約しました'),
        // recordDestinationId is deliberately not shown (plan 28):
        // on a reservation it is the creator's desired/template
        // value, not the physical destination — torne's 3倍
        // template carries 'USBHDD' while the recording lands on
        // the internal HDD (the resulting title reports 'HDD').
        // Presenting it as 録画先 would state something the device
        // itself contradicts. It stays editable in the edit form,
        // which is a raw-field editor.
        const SizedBox(height: 24),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ScheduleFormPage.edit(reg, s),
                ),
              ),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('編集'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ScheduleFormPage.timeChange(reg, s),
                ),
              ),
              icon: const Icon(Icons.schedule),
              label: const Text('時刻を変更'),
            ),
            OutlinedButton.icon(
              onPressed: () => _delete(context, ref),
              icon: const Icon(Icons.delete_outline),
              label: const Text('削除'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) =>
      deleteScheduleWithConfirmation(
        context: context,
        ref: ref,
        reg: reg,
        schedule: schedule,
        onDeleted: onDeleted,
        popAfter: true,
      );
}
