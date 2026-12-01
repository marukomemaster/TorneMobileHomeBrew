/// Home / status screen (plan 5.6 item 1): a summary of the selected
/// nasne — device information, HDD usage, live status (now/next
/// programmes and CA/EMM messages), recording failures, network and
/// B-CAS information. Each section fetches independently and offers
/// its own retry; the app bar refresh reloads everything.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/state.dart';
import '../core/core.dart';
import 'auto_record_screen.dart';
import 'epg_search_screen.dart';
import 'format.dart';
import 'ranking_screen.dart';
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

/// The launcher's HDD chip: the connected unit's used
/// percentage over its name, in the official app's dark
/// chip. Shown only when a usage figure exists — a unit
/// whose HDD details have not landed (or failed) shows no
/// chip rather than a made-up number.
class _HddChip extends ConsumerWidget {
  const _HddChip({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = ref.watch(hddDetailsProvider(reg)).value;
    if (details == null) return const SizedBox.shrink();
    var totalBytes = 0;
    var usedBytes = 0;
    for (final detail in details) {
      final info = detail.info;
      if (info == null) continue;
      // Unmounted / unregistered external drives are not
      // part of the unit's usable storage (see _HddTile).
      if (detail.entry.id != 0 &&
          (!detail.entry.mounted || !detail.entry.registered)) {
        continue;
      }
      totalBytes += info.totalBytes;
      usedBytes += info.usedBytes;
    }
    if (totalBytes <= 0) return const SizedBox.shrink();
    final percent = (usedBytes * 100 / totalBytes).round();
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

/// The launcher's two button columns. The big buttons are
/// the five main destinations; the small ones are the
/// reservation list, the auto-record rules and settings —
/// the side column of the official home, with this app's
/// おまかせ録画 in it (the feature the reskin must keep in
/// reach, owner request 2026-12-01).
class _TorneLauncher extends ConsumerWidget {
  const _TorneLauncher({required this.reg});

  final RegisteredNasne reg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void selectTab(int index) =>
        ref.read(tabIndexProvider.notifier).select(index);
    void push(Widget page) => Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => page));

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
      _TorneBigEntry(
        katakana: 'ランキング',
        english: 'RANKING',
        icon: Icons.emoji_events,
        ramp: TornePalette.rankingPink,
        onTap: () => push(const RankingScreen()),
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
    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < big.length; i++) ...[
                if (i > 0) const SizedBox(height: 16),
                big[i],
              ],
            ],
          ),
        ),
        SizedBox(
          width: 84,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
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
          size: 88,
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
          size: 56,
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
