/// Home / status screen (plan 5.6 item 1): a summary of the selected
/// nasne — device information, HDD usage, live status (now/next
/// programmes and CA/EMM messages), recording failures, network and
/// B-CAS information. Each section fetches independently and offers
/// its own retry; the app bar refresh reloads everything.
library;

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/auto_record_providers.dart';
import '../app/bs_epg_providers.dart';
import '../app/cs_epg_providers.dart';
import '../app/state.dart';
import '../core/core.dart';
import 'auto_record_screen.dart';
import 'epg_search_screen.dart';
import 'format.dart';
import 'home_korosuke_policy.dart';
import 'torne_style_policy.dart';
import 'tv_focus.dart';
import 'widgets.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final registrations = ref.watch(registrationsProvider);
    final selected = ref.watch(selectedRegistrationProvider);
    // The torne-style reskin (torne_style_policy.dart): on
    // the standard Android edition the home tab is the
    // official app's round-button launcher. The status list
    // below stays as the unit detail page the launcher links
    // to, so none of its information is lost.
    final torne = ref.watch(torneStyleProvider);
    if (torne && registrations.hasValue && selected != null) {
      return _TorneHome(reg: selected);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('torne mobile HB'),
        actions: [
          if (selected != null)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: '更新',
              onPressed: () => invalidateDeviceData(ref, selected),
            ),
        ],
      ),
      body: registrations.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(
          message: '登録情報の読み込みに失敗しました。',
          onRetry: () => ref.read(registrationsProvider.notifier).reload(),
        ),
        data: (_) {
          if (selected == null) {
            return NoDeviceView(
              onRegister: () =>
                  ref.read(tabIndexProvider.notifier).select(AppTabs.settings),
            );
          }
          return _StatusList(reg: selected);
        },
      ),
    );
  }
}

class _StatusList extends ConsumerWidget {
  const _StatusList({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () async => invalidateDeviceData(ref, reg),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          // TV: the status list is display-only content; its
          // first and last sections hold focus (TvFocusAnchor)
          // so D-pad traversal can scroll through the whole
          // list (plan 123).
          TvFocusAnchor(child: _DeviceSection(reg: reg)),
          _HddSection(reg: reg),
          _LiveSection(reg: reg),
          _RecNgSection(reg: reg),
          _NetworkSection(reg: reg),
          TvFocusAnchor(child: _BcasSection(reg: reg)),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _DeviceSection extends ConsumerWidget {
  const _DeviceSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(deviceInfoProvider(reg));
    return SectionCard(
      title: '本体情報',
      icon: Icons.router_outlined,
      child: asyncSection(
        info,
        (d) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FieldRow(label: '名称', value: d.name),
            FieldRow(
              label: 'ソフトウェア',
              value: softwareVersionLabel(d.softwareVersion),
            ),
            if (d.currDate != null) FieldRow(label: '本体時刻', value: d.currDate!),
            if (d.pref != null || d.areaIdentifierCode != null)
              FieldRow(
                label: '地域',
                value: areaLabel(d.areaIdentifierCode, d.pref),
              ),
            FieldRow(label: 'アドレス', value: reg.host),
            if (d.updateExists == true)
              const FieldRow(label: '更新', value: 'ソフトウェア更新があります'),
          ],
        ),
        onRetry: () => ref.invalidate(deviceInfoProvider(reg)),
      ),
    );
  }
}

class _HddSection extends ConsumerWidget {
  const _HddSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hdds = ref.watch(hddDetailsProvider(reg));
    return SectionCard(
      title: 'HDD',
      icon: Icons.storage_outlined,
      child: asyncSection(
        hdds,
        (list) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final detail in list) _HddTile(detail: detail),
            if (list.isEmpty) const Text('HDD が見つかりません'),
          ],
        ),
        onRetry: () => ref.invalidate(hddDetailsProvider(reg)),
      ),
    );
  }
}

class _HddTile extends StatelessWidget {
  const _HddTile({required this.detail});

  final HddDetail detail;

  @override
  Widget build(BuildContext context) {
    final entry = detail.entry;
    final info = detail.info;
    // Drives are told apart by id (id 0 is internal): the list
    // response's internalFlag is inverted from its name, so
    // HddEntry.internal must not drive this label (plan 89.8/116).
    final label = entry.id == 0 ? '内蔵 HDD' : '外付け HDD';
    // An external entry that is not mounted or not registered is
    // shown as not connected, like the official UI, instead of
    // as a detail fetch failure (plan 116).
    if (entry.id != 0 && (!entry.mounted || !entry.registered)) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 4),
        child: Text('外付け HDD (未接続)'),
      );
    }
    if (info == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text('$label (詳細を取得できませんでした)'),
      );
    }
    final ratio = info.totalBytes > 0 ? info.usedBytes / info.totalBytes : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            info.name.isEmpty ? label : '$label: ${info.name}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: ratio.clamp(0.0, 1.0)),
          const SizedBox(height: 6),
          Text(
            '空き ${formatBytes(info.freeBytes)} / 全体 ${formatBytes(info.totalBytes)}'
            ' (使用 ${formatBytes(info.usedBytes)})',
          ),
        ],
      ),
    );
  }
}

class _LiveSection extends ConsumerWidget {
  const _LiveSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(liveStatusProvider(reg));
    return SectionCard(
      title: 'ライブ状態',
      icon: Icons.live_tv_outlined,
      child: asyncSection(live, (status) {
        final eit = status.eitPf;
        final messages = [...status.caMessages, ...status.emmMessages];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (eit.populated) ...[
              if (eit.present != null)
                FieldRow(label: '現在の番組', value: _programText(eit.present!)),
              if (eit.following != null)
                FieldRow(label: '次の番組', value: _programText(eit.following!)),
            ] else
              const Text('現在・次の番組情報は取得できませんでした'),
            const SizedBox(height: 4),
            if (messages.isEmpty)
              const Text('メッセージはありません')
            else
              for (final m in messages)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.warning_amber_outlined, size: 18),
                      const SizedBox(width: 6),
                      Expanded(child: Text(m)),
                    ],
                  ),
                ),
          ],
        );
      }, onRetry: () => ref.invalidate(liveStatusProvider(reg))),
    );
  }

  String _programText(ProgramInfo p) {
    final title = p.title ?? '(番組名なし)';
    if (p.startTime == null) return title;
    return '$title (${formatTimeJst(p.startTime!)})';
  }
}

class _RecNgSection extends ConsumerWidget {
  const _RecNgSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recNg = ref.watch(recNgProvider(reg));
    return SectionCard(
      title: '録画失敗',
      icon: Icons.videocam_off_outlined,
      child: asyncSection(
        recNg,
        (items) => items.isEmpty
            ? const Text('録画失敗はありません')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '${item.startTime != null ? formatDateTimeJst(item.startTime!) : ''}'
                        ' ${item.title ?? '(タイトルなし)'}',
                      ),
                    ),
                ],
              ),
        onRetry: () => ref.invalidate(recNgProvider(reg)),
      ),
    );
  }
}

class _NetworkSection extends ConsumerWidget {
  const _NetworkSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final network = ref.watch(networkInfoProvider(reg));
    return SectionCard(
      title: 'ネットワーク',
      icon: Icons.lan_outlined,
      child: asyncSection(
        network,
        (n) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FieldRow(label: 'IP アドレス', value: n.ipv4Addr),
            if (n.gateway != null) FieldRow(label: 'ゲートウェイ', value: n.gateway!),
            FieldRow(label: 'DHCP', value: n.dhcpEnabled ? '有効' : '無効'),
            FieldRow(label: 'MAC アドレス', value: maskMac(n.macAddr)),
          ],
        ),
        onRetry: () => ref.invalidate(networkInfoProvider(reg)),
      ),
    );
  }
}

/// The unit status as a pushed page: where the torne-style
/// launcher sends the viewer who wants the detail the home
/// tab used to open on (device information, HDD, live
/// status, recording failures, network, B-CAS). The body is
/// the same _StatusList the classic home tab shows — the
/// reskin moves it, it does not drop it.
class _UnitStatusPage extends ConsumerWidget {
  const _UnitStatusPage({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('本体情報'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '更新',
            onPressed: () => invalidateDeviceData(ref, reg),
          ),
        ],
      ),
      body: _StatusList(reg: reg),
    );
  }
}

/// The torne-style home (owner request 2026-12-01, stage 1):
/// the official app's launcher shape — large glossy round
/// buttons down the middle with katakana + English labels, a
/// smaller button column beside them, and the connected
/// unit's HDD usage as a dark chip at the top left. Every
/// button lands on a screen the app already has; the unit
/// status the home tab used to open on lives one tap away
/// under 本体情報を見る (see _UnitStatusPage).
class _TorneHome extends ConsumerWidget {
  const _TorneHome({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: TorneBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
                child: Row(
                  children: [
                    _HddChip(reg: reg),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.refresh),
                      color: TornePalette.slate,
                      tooltip: '更新',
                      onPressed: () => invalidateDeviceData(ref, reg),
                    ),
                  ],
                ),
              ),
              _KorosukeBubble(reg: reg),
              Expanded(child: _TorneLauncher(reg: reg)),
              TextButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => _UnitStatusPage(reg: reg)),
                ),
                icon: const Icon(Icons.info_outline, size: 18),
                label: const Text('本体情報を見る'),
                style: TextButton.styleFrom(
                  foregroundColor: TornePalette.slate,
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// The launcher's HDD chip: the connected unit's
/// remaining (free) percentage over its name, in the
/// official app's dark chip — the official app's chip
/// reads remaining, so a nearly empty unit shows 98%,
/// not 2% (owner report 2026-12-01: the first build
/// showed used and read backwards). Shown only when a
/// usage figure exists — a unit whose HDD details have
/// not landed (or failed) shows no chip rather than a
/// made-up number.
class _HddChip extends ConsumerWidget {
  const _HddChip({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = ref.watch(hddDetailsProvider(reg)).value;
    if (details == null) return const SizedBox.shrink();
    final percent = _hddFreePercent(details);
    if (percent == null) return const SizedBox.shrink();
    final name = ref.watch(deviceInfoProvider(reg)).value?.name;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF546E7A), Color(0xFF263238)],
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.65)),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$percent%',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
          Text(
            name == null || name.isEmpty ? reg.friendlyName : name,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.75),
              fontSize: 10,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// The unit's remaining-space percentage over its usable
/// drives, or null when no drive's figures have landed:
/// the summation the HDD chip and Korosuke's word share.
/// Unmounted / unregistered external drives are not part
/// of the unit's usable storage (see _HddTile).
int? _hddFreePercent(List<HddDetail> details) {
  var totalBytes = 0;
  var freeBytes = 0;
  for (final detail in details) {
    final info = detail.info;
    if (info == null) continue;
    if (detail.entry.id != 0 &&
        (!detail.entry.mounted || !detail.entry.registered)) {
      continue;
    }
    totalBytes += info.totalBytes;
    freeBytes += info.freeBytes;
  }
  if (totalBytes <= 0) return null;
  return (freeBytes * 100 / totalBytes).round();
}

/// Korosuke's speech bubble (owner request 2026-12-02):
/// one line from the assistant about what the app knows,
/// in the space the bottom-anchored launcher leaves at
/// the top of the home — the official app's mascot bubble
/// re-cast with this app's own assistant (the name
/// Korosuke and the owner's face photo of the character
/// as the avatar; no Sony artwork).
/// Which line, of the candidates the facts support, is
/// the pure policy's call (home_korosuke_policy.dart);
/// this widget only gathers the facts from the providers
/// the home already reads, plus the title list for the
/// unwatched count and the held guides for the news
/// lines (the next premiere, the next programme with a
/// familiar face). A fact whose fetch has not landed
/// drops its line rather than guessing, and the greeting
/// always remains, so the bubble is never empty. A tap
/// cycles to the next candidate when there is more than
/// one. The bubble sits above the launcher's Expanded, so
/// it keeps its place on short screens and the launcher
/// scrolls under it, as it already did.
class _KorosukeBubble extends ConsumerStatefulWidget {
  const _KorosukeBubble({required this.reg});

  final RegisteredNasne reg;

  @override
  ConsumerState<_KorosukeBubble> createState() => _KorosukeBubbleState();
}

class _KorosukeBubbleState extends ConsumerState<_KorosukeBubble> {
  int _index = 0;

  // Memoized guide-news scans (light edition, 2026-12-08).
  // korosukeNewProgramme walks every event of every held
  // guide, and the cast pair re-parses every recorded
  // title's text and substring-searches the guides' next
  // 48 hours; before this memo the scans re-ran on every
  // rebuild — each guide landing band by band, each
  // progressive titles stage, every line-cycling tap — and
  // at startup they competed with the guide fetches
  // themselves. The scans depend only on the three held
  // guides, the schedule list, the titles stage and the
  // clock, so their results are kept while all of those
  // are unchanged. The clock enters in ten-minute buckets:
  // the windows the policies read are 24 / 48 hours, so a
  // bucket step cannot move a candidate across a boundary
  // by more than the bucket.
  List<Object?>? _newsInputs;
  ({DateTime start, String title})? _newsNewProgramme;
  ({String name, DateTime start, String title})? _newsCastProgramme;

  bool _newsInputsUnchanged(List<Object?> inputs) {
    final held = _newsInputs;
    if (held == null || held.length != inputs.length) return false;
    for (var i = 0; i < inputs.length; i++) {
      if (!identical(held[i], inputs[i]) && held[i] != inputs[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final reg = widget.reg;
    final now = DateTime.now();
    final log = ref.watch(autoRecordLogProvider);
    final latest = korosukeLatestCheckReservation(
      [
        for (final e in log)
          KorosukeLogLine(
            at: e.at,
            regName: e.regName,
            createdReservation: e.kind == AutoRecordLogKind.reserved,
            // The light edition has no keyword-less
            // auto-pick, so no log line is ever an
            // auto-pick reservation.
            byAutoPick: false,
            title: e.title,
          ),
      ],
      regName: reg.friendlyName,
      now: now,
    );
    final schedules = ref.watch(schedulesProvider(reg)).value;
    final today = schedules == null
        ? null
        : korosukeTodaySchedules(schedules, now);
    final stage = ref.watch(titlesProvider(reg)).value;
    final hdd = ref.watch(hddDetailsProvider(reg)).value;
    // The guide news: the next premiere and the next
    // programme with a familiar face, read off the held
    // guides (the same futures the auto record check
    // reads, so no fetch of the bubble's own). A band
    // whose guide has not landed contributes nothing
    // yet, and without the schedule list the
    // already-reserved exclusion cannot run — both
    // facts stay unknown until their inputs land, and
    // the candidates appear then.
    final terrestrialGuide = ref.watch(epgGuideProvider(reg)).value;
    final bsGuide = ref.watch(bsEpgGuideProvider(reg)).value;
    final csGuide = ref.watch(csEpgGuideProvider(reg)).value;
    final guides = <EpgGuide>[?terrestrialGuide, ?bsGuide, ?csGuide];
    // The two guide-news scans, memoized on their inputs
    // (see _newsInputs above): a rebuild with the same held
    // guides, schedules and titles stage reuses the last
    // results instead of rescanning.
    final newsInputs = <Object?>[
      terrestrialGuide,
      bsGuide,
      csGuide,
      schedules,
      stage,
      now.millisecondsSinceEpoch ~/ 600000,
    ];
    if (!_newsInputsUnchanged(newsInputs)) {
      _newsInputs = newsInputs;
      _newsNewProgramme = schedules == null || guides.isEmpty
          ? null
          : korosukeNewProgramme(guides, schedules, now);
      _newsCastProgramme = schedules == null || guides.isEmpty
          ? null
          : korosukeCastProgramme(
              guides,
              schedules,
              stage == null ? const [] : korosukeFrequentCast(stage.titles),
              now,
            );
    }
    final newProgramme = _newsNewProgramme;
    final castProgramme = _newsCastProgramme;
    final lines = korosukeLines(
      KorosukeFacts(
        autoRecordedTitle: latest?.title,
        autoRecordedByAutoPick: latest?.byAutoPick ?? false,
        newProgrammeStart: newProgramme?.start,
        newProgrammeTitle: newProgramme?.title,
        castPerformerName: castProgramme?.name,
        castProgrammeStart: castProgramme?.start,
        castProgrammeTitle: castProgramme?.title,
        todayScheduleCount: today?.count ?? 0,
        nextScheduleStart: today?.nextStart,
        nextScheduleTitle: today?.nextTitle,
        unwatchedCount: stage?.titles.where((t) => t.newFlag).length,
        hddFreePercent: hdd == null ? null : _hddFreePercent(hdd),
      ),
      now,
    );
    final index = _index % lines.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _KorosukeAvatar(),
          const SizedBox(width: 10),
          Expanded(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // The bubble's tail: a white diamond tucked
                // behind the bubble's left edge, pointing
                // at the avatar.
                Positioned(
                  left: -5,
                  top: 14,
                  child: Transform.rotate(
                    angle: math.pi / 4,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        border: Border(
                          left: BorderSide(color: TornePalette.cardBorder),
                          bottom: BorderSide(color: TornePalette.cardBorder),
                        ),
                      ),
                    ),
                  ),
                ),
                Material(
                  color: Colors.white,
                  elevation: 1,
                  shadowColor: Colors.black26,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: lines.length > 1
                        ? () => setState(
                            () => _index = (_index + 1) % lines.length,
                          )
                        : null,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: TornePalette.cardBorder),
                      ),
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text(
                                'コロ助',
                                style: TextStyle(
                                  color: TornePalette.slate,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              if (lines.length > 1)
                                Text(
                                  '${index + 1}/${lines.length}',
                                  style: const TextStyle(
                                    color: TornePalette.labelGrey,
                                    fontSize: 10,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            lines[index],
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: TornePalette.slate,
                              fontSize: 13.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The bundled asset path of Korosuke's face photo
/// (owner-supplied, 2026-12-02).
const korosukeAvatarAsset = 'assets/images/korosuke_avatar.png';

/// Korosuke's avatar: the owner's face photo of the
/// character, clipped to the same 40px disc the bubble
/// has always carried (owner request 2026-12-02 — the
/// code-drawn pink disc with the character コ read as
/// lonely). If the asset ever fails to load, the disc
/// falls back to that drawn form, so the bubble never
/// loses its face.
class _KorosukeAvatar extends StatelessWidget {
  const _KorosukeAvatar();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 3)),
        ],
      ),
      child: ClipOval(
        child: Image.asset(
          korosukeAvatarAsset,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) =>
              const _KorosukeAvatarDisc(),
        ),
      ),
    );
  }
}

/// The drawn fallback avatar: a glossy disc in the
/// ranking buttons' pink ramp with the character コ,
/// shown only when the bundled face photo cannot load.
class _KorosukeAvatarDisc extends StatelessWidget {
  const _KorosukeAvatarDisc();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: TornePalette.rankingPink,
          stops: [0, 0.55, 1],
        ),
      ),
      child: const Center(
        child: Text(
          'コ',
          style: TextStyle(
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            shadows: [Shadow(color: Colors.black38, offset: Offset(0, 1))],
          ),
        ),
      ),
    );
  }
}

/// The launcher's two button columns. The big buttons are
/// the five main destinations; the small ones are the
/// reservation list, the auto-record rules and settings —
/// the side column of the official home, with this app's
/// おまかせ録画 in it (the feature the reskin must keep in
/// reach, owner request 2026-12-01).
///
/// The spare height of the space the group is given is
/// split around it — five parts above, four below (see
/// torneHomeSpaceAboveWeight in torne_style_policy.dart)
/// — so the group floats in the lower middle of the
/// screen, thumb-near like the official home's, with no
/// single void collecting anywhere (owner reports
/// 2026-12-02: the centred first build left the dead
/// space at the bottom, the bottom-anchored second build
/// left it all between the Korosuke bubble and the
/// buttons, and both read as unbalanced). The split is
/// computed from the measured space, not flexed, because
/// the group lives in a scroll view whose height is
/// unbounded. The two columns keep their relative
/// arrangement — the small column stays centred on the
/// big one — only the whole group moves. On a screen too
/// short for the group, the spare space is already zero
/// and the group scrolls instead of overflowing.
class _TorneLauncher extends ConsumerWidget {
  const _TorneLauncher({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void selectTab(int index) =>
        ref.read(tabIndexProvider.notifier).select(index);
    void push(Widget page) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

    // The light edition (owner decision 2026-12-08) drops
    // the ranking screen, so the launcher has no RANKING
    // button: the four destinations below are the whole
    // big column. Everything else about the launcher is
    // the torne-style home as shipped.
    final big = <_TorneBigEntry>[
      _TorneBigEntry(
        katakana: 'テレビ',
        english: 'TV',
        icon: Icons.tv,
        ramp: TornePalette.tvBlue,
        onTap: () => selectTab(AppTabs.live),
      ),
      _TorneBigEntry(
        katakana: 'ビデオ',
        english: 'VIDEO',
        icon: Icons.movie,
        ramp: TornePalette.videoOrange,
        onTap: () => selectTab(AppTabs.titles),
      ),
      _TorneBigEntry(
        katakana: 'バングミヒョウ',
        english: 'GUIDE',
        icon: Icons.grid_view,
        ramp: TornePalette.guidePurple,
        onTap: () => selectTab(AppTabs.epg),
      ),
      _TorneBigEntry(
        katakana: 'バングミケンサク',
        english: 'SEARCH',
        icon: Icons.search,
        ramp: TornePalette.searchOlive,
        onTap: () => push(EpgSearchScreen(reg: reg)),
      ),
    ];
    final small = <_TorneSmallEntry>[
      _TorneSmallEntry(
        label: '予約',
        icon: Icons.event_note,
        ramp: TornePalette.scheduleRed,
        onTap: () => selectTab(AppTabs.schedules),
      ),
      _TorneSmallEntry(
        label: 'おまかせ',
        icon: Icons.eco,
        ramp: TornePalette.autoRecordTeal,
        onTap: () => push(const AutoRecordScreen()),
      ),
      _TorneSmallEntry(
        label: '設定',
        icon: Icons.settings,
        ramp: TornePalette.settingsGreen,
        onTap: () => selectTab(AppTabs.settings),
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        // The spare height, shared above and below the
        // group by the policy weights; zero on a screen
        // too short for the group, which then scrolls.
        // The trailing 4 under the group is part of its
        // footprint, so it comes off the spare first.
        final spare = constraints.maxHeight - torneHomeLauncherGroupHeight - 4;
        final above = spare > 0
            ? spare *
                  torneHomeSpaceAboveWeight /
                  (torneHomeSpaceAboveWeight + torneHomeSpaceBelowWeight)
            : 0.0;
        final below = spare > 0 ? spare - above : 0.0;
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              children: [
                SizedBox(height: above),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < big.length; i++) ...[
                            if (i > 0)
                              const SizedBox(height: torneHomeBigEntryGap),
                            big[i],
                          ],
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 84,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < small.length; i++) ...[
                            if (i > 0) const SizedBox(height: 22),
                            small[i],
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
                SizedBox(height: below),
                const SizedBox(height: 4),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One big launcher entry: the katakana + English label,
/// right-aligned, beside its glossy button — the official
/// home's signature row.
class _TorneBigEntry extends StatelessWidget {
  const _TorneBigEntry({
    required this.katakana,
    required this.english,
    required this.icon,
    required this.ramp,
    required this.onTap,
  });

  final String katakana;
  final String english;
  final IconData icon;
  final List<Color> ramp;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              katakana,
              style: const TextStyle(
                color: TornePalette.labelGrey,
                fontSize: 11,
                letterSpacing: 1,
              ),
            ),
            Text(
              english,
              style: const TextStyle(
                color: TornePalette.slate,
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: 2,
              ),
            ),
          ],
        ),
        const SizedBox(width: 12),
        _GlossyButton(
          size: torneHomeBigButtonSize,
          icon: icon,
          ramp: ramp,
          semanticLabel: english,
          onTap: onTap,
        ),
      ],
    );
  }
}

/// One small launcher entry: a small glossy button with a
/// short label under it (the official side column is
/// icon-only; the labels keep this app's extra destinations
/// — おまかせ above all — recognisable).
class _TorneSmallEntry extends StatelessWidget {
  const _TorneSmallEntry({
    required this.label,
    required this.icon,
    required this.ramp,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final List<Color> ramp;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _GlossyButton(
          size: torneHomeSmallButtonSize,
          icon: icon,
          ramp: ramp,
          semanticLabel: label,
          onTap: onTap,
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: const TextStyle(color: TornePalette.slate, fontSize: 10),
        ),
      ],
    );
  }
}

/// A glossy round launcher button: a vertical colour ramp
/// under a white rim, with a soft highlight across the top
/// — the official home's buttons, drawn with gradients
/// rather than image assets.
class _GlossyButton extends StatelessWidget {
  const _GlossyButton({
    required this.size,
    required this.icon,
    required this.ramp,
    required this.semanticLabel,
    required this.onTap,
  });

  final double size;
  final IconData icon;
  final List<Color> ramp;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: ramp,
            stops: const [0, 0.55, 1],
          ),
          border: Border.all(color: Colors.white, width: size * 0.055),
          boxShadow: const [
            BoxShadow(
              color: Colors.black26,
              blurRadius: 10,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Stack(
              children: [
                // The gloss: a white sheen fading down from
                // the top of the circle.
                Positioned(
                  top: size * 0.06,
                  left: size * 0.15,
                  right: size * 0.15,
                  height: size * 0.36,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.all(
                        Radius.elliptical(size, size * 0.36),
                      ),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withValues(alpha: 0.75),
                          Colors.white.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Icon(
                    icon,
                    color: Colors.white,
                    size: size * 0.44,
                    shadows: const [
                      Shadow(color: Colors.black38, offset: Offset(0, 1.5)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BcasSection extends ConsumerWidget {
  const _BcasSection({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bcas = ref.watch(bcasInfoProvider(reg));
    return SectionCard(
      title: 'B-CAS',
      icon: Icons.badge_outlined,
      child: asyncSection(
        bcas,
        (b) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (b.cardId != null)
              FieldRow(label: 'カード ID', value: maskTail(b.cardId!)),
            if (b.status != null) FieldRow(label: '状態', value: b.status!),
            if (b.info != null) FieldRow(label: '情報', value: b.info!),
            if (b.cardId == null && b.status == null && b.info == null)
              const Text('B-CAS 情報を取得できませんでした'),
          ],
        ),
        onRetry: () => ref.invalidate(bcasInfoProvider(reg)),
      ),
    );
  }
}
