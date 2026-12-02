/// Settings screen (plan 5.6 item 4): registration management only —
/// SSDP discovery, manual address registration (both verified by
/// PINVerify through the RegistrationService), re-verification, and
/// unregistration. Device settings themselves are out of the v1
/// scope (plan 1.2).
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/auto_pick_providers.dart';
import '../app/auto_record_providers.dart';
import '../app/remote_cast_providers.dart';
import '../app/debug_log.dart';
import '../app/external_browser.dart';
import '../app/log_export.dart';
import '../app/log_folder.dart';
import '../app/log_share.dart';
import '../app/providers.dart';
import '../app/state.dart';
import '../app/store_directory.dart';
import '../core/core.dart';
import 'auto_record_screen.dart';
import 'ranking_screen.dart';
import 'remote_cast_screen.dart';
import 'dtcp_credential_screen.dart';
import 'epg_hidden_genres_screen.dart';
import 'error_messages.dart';
import 'format.dart';
import 'hidden_channels_screen.dart';
import 'player_dialogue_policy.dart';
import 'player_hwdec_policy.dart';
import 'player_volume_policy.dart';
import 'startup_screen_policy.dart';
import 'subtitle_settings_screen.dart';
import 'tv_focus.dart';
import 'widgets.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _searching = false;
  List<NasneDevice>? _found;
  String? _searchError;
  bool _registering = false;
  bool _sharingLogs = false;
  bool _openingLogFolder = false;
  bool _exportingLogs = false;
  final _manualHost = TextEditingController();

  @override
  void dispose() {
    _manualHost.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final registrations = ref.watch(registrationsProvider);
    final selected = ref.watch(selectedRegistrationProvider);
    final debugSettings = ref.watch(debugSettingsProvider);
    final autoRecordRules = ref.watch(autoRecordRulesProvider);
    final autoPickSettings = ref.watch(autoPickSettingsProvider);
    final remoteCastTarget = ref.watch(remoteCastTargetProvider);
    final storeDir = ref.watch(storeDirectoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          // TV: the first and last items of the list hold focus
          // (TvFocusAnchor) so D-pad traversal can scroll to both
          // ends of the list (plan 123; the footer below was
          // unreachable by remote before this, plan 121).
          TvFocusAnchor(child: _sectionTitle(context, '登録済み nasne')),
          registrations.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Padding(
              padding: const EdgeInsets.all(16),
              child: Text(userMessageForError(e)),
            ),
            data: (list) => Column(
              children: [
                if (list.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('登録済みの nasne はありません。下の「探す」か手動登録で追加してください。'),
                  ),
                for (final reg in list)
                  ListTile(
                    // Tapping the row selects the device, as the
                    // radio icon promises; the popup menu keeps
                    // the same action for discoverability.
                    onTap: selected?.host == reg.host
                        ? null
                        : () => _onRegistrationAction('select', reg),
                    leading: Icon(
                      selected?.host == reg.host
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(reg.friendlyName),
                    subtitle: Text('${reg.host}\nMAC ${maskMac(reg.macAddr)}'),
                    isThreeLine: true,
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) =>
                          _onRegistrationAction(action, reg),
                      itemBuilder: (context) => [
                        if (selected?.host != reg.host)
                          const PopupMenuItem(
                            value: 'select',
                            child: Text('この nasne を使う'),
                          ),
                        const PopupMenuItem(
                          value: 'verify',
                          child: Text('登録を検証'),
                        ),
                        const PopupMenuItem(
                          value: 'home',
                          child: Text('nasne HOME を開く'),
                        ),
                        const PopupMenuItem(
                          value: 'remove',
                          child: Text('登録を解除'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const Divider(),
          _sectionTitle(context, 'nasne を探す'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FilledButton.icon(
                  onPressed: _searching ? null : _discover,
                  icon: const Icon(Icons.search),
                  label: Text(_searching ? '検索中…' : 'LAN 内の nasne を探す'),
                ),
                if (_searchError != null) ...[
                  const SizedBox(height: 8),
                  Text(_searchError!),
                  const SizedBox(height: 12),
                  const DiscoveryChecklist(),
                ],
                if (_found != null) ...[
                  const SizedBox(height: 8),
                  if (_found!.isEmpty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('見つかりませんでした。'),
                        const SizedBox(height: 12),
                        const DiscoveryChecklist(),
                        const SizedBox(height: 12),
                        FilledButton.tonal(
                          onPressed: _searching ? null : _discover,
                          child: const Text('もう一度探す'),
                        ),
                        const SizedBox(height: 8),
                        const Text('それでも見つからない場合は、下の手動登録も使えます。'),
                      ],
                    )
                  else
                    for (final device in _found!)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.tv_outlined),
                        title: Text(device.friendlyName),
                        subtitle: Text(device.host),
                        trailing: FilledButton.tonal(
                          onPressed: _registering
                              ? null
                              : () => _registerDevice(device),
                          child: const Text('登録'),
                        ),
                      ),
                ],
              ],
            ),
          ),
          const Divider(),
          _sectionTitle(context, '手動登録'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTextField(
                  controller: _manualHost,
                  decoration: const InputDecoration(
                    labelText: 'IP アドレス / ホスト名',
                    hintText: '192.168.11.129',
                  ),
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => FocusScope.of(context).unfocus(),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _registering ? null : _registerManual,
                  icon: const Icon(Icons.add),
                  label: const Text('登録'),
                ),
              ],
            ),
          ),
          const Divider(),
          _sectionTitle(context, '番組表'),
          SwitchListTile(
            title: const Text('サブチャンネルを表示'),
            subtitle: const Text('番組表にサブチャンネル (2 / 3 チャンネル) を含めます'),
            value: ref.watch(showSubchannelsProvider),
            onChanged: (value) =>
                ref.read(showSubchannelsProvider.notifier).set(value),
          ),
          ListTile(
            title: const Text('見ないジャンル'),
            subtitle: const Text('選んだジャンルの番組は番組表で空白表示になります'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const EpgHiddenGenresScreen(),
              ),
            ),
          ),
          ListTile(
            title: const Text('見ないチャンネル'),
            subtitle: const Text('選んだチャンネルは TV視聴と番組表に表示されなくなります'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const HiddenChannelsScreen(),
              ),
            ),
          ),
          const Divider(),
          _sectionTitle(context, '再生'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('再生画質', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('元画質 (DR)')),
                    ButtonSegment(value: true, label: Text('モバイル')),
                  ],
                  selected: {ref.watch(playbackQualityProvider)},
                  onSelectionChanged: (selection) => ref
                      .read(playbackQualityProvider.notifier)
                      .set(selection.first),
                ),
                const SizedBox(height: 8),
                Text(
                  'TV 視聴と録画再生を開始するときの画質です。'
                  '各視聴画面で画質を変更すると、この値も更新されます。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          // The playback buffer setting is mobile / TV only
          // this round (plan 126); the desktop builds do not
          // show it.
          if (!isDesktopStorePlatform) const PlaybackBufferSetting(),
          // The video decode mode is offered on Android and
          // the desktop builds (plan 139; widened to desktop
          // after the owner's Windows audio-only report,
          // 2026-11-30): the player honours the stored mode
          // on every platform, so the choice belongs wherever
          // the decode path can be steered. iOS is the
          // exception (see player_hwdec_policy.dart).
          if (showsVideoHwdecSetting(
            isAndroid: Platform.isAndroid,
            isMacOS: Platform.isMacOS,
            isLinux: Platform.isLinux,
            isWindows: Platform.isWindows,
          ))
            const VideoHwdecSetting(),
          // The volume boost follows the decode mode's
          // platforms: it answers recordings that play far
          // too quietly (movies, on the desktop builds
          // above all), and the player applies the stored
          // level before open wherever it can be chosen
          // (see player_volume_policy.dart).
          if (showsVolumeBoostSetting(
            isAndroid: Platform.isAndroid,
            isMacOS: Platform.isMacOS,
            isLinux: Platform.isLinux,
            isWindows: Platform.isWindows,
          ))
            const VolumeBoostSetting(),
          // The dialogue enhancement follows the volume
          // boost's platforms: it answers movies whose
          // dialogue drowns under the music, and the
          // player applies the stored choice before open
          // wherever it can be chosen (see
          // player_dialogue_policy.dart).
          if (showsDialogueEnhanceSetting(
            isAndroid: Platform.isAndroid,
            isMacOS: Platform.isMacOS,
            isLinux: Platform.isLinux,
            isWindows: Platform.isWindows,
          ))
            const DialogueEnhanceSetting(),
          // The subtitle display settings (owner request,
          // 2026-12-02): the stored caption default and
          // style, on a screen of their own with a style
          // preview (see subtitle_settings_screen.dart).
          // Offered on every platform: the choices steer
          // the player's caption path wherever it runs,
          // unlike the boost / dialogue choices above,
          // whose scope follows the reports they answer.
          ListTile(
            title: const Text('字幕表示設定'),
            subtitle: Text(
              subtitleSettingsSummary(ref.watch(subtitleSettingsProvider)),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const SubtitleSettingsScreen(),
              ),
            ),
          ),
          SwitchListTile(
            title: const Text('CM自動スキップ'),
            subtitle: const Text('録画再生で、短いチャプター区間をCMとみなして自動で飛ばします'),
            value: ref.watch(cmAutoSkipProvider),
            onChanged: (value) =>
                ref.read(cmAutoSkipProvider.notifier).set(value),
          ),
          // Next-episode auto-play (owner request,
          // 2026-12-02): the same series' next episode,
          // read from the recorded titles, is offered
          // just before a recording ends and started
          // when it completes (see
          // player_next_episode_policy.dart). On by
          // default, the reference app's default.
          SwitchListTile(
            title: const Text('次話を自動連続再生'),
            subtitle: const Text('録画再生の終了15秒前に次話を表示し、終わったら自動で次話を再生します'),
            value: ref.watch(nextEpisodeAutoPlayProvider),
            onChanged: (value) =>
                ref.read(nextEpisodeAutoPlayProvider.notifier).set(value),
          ),
          const Divider(),
          // The startup screen choice (owner request,
          // 2026-12-02): an app-level behaviour, grouped
          // after the playback section it sits next to in
          // effect (the shell's first tab).
          _sectionTitle(context, 'アプリ'),
          const StartupScreenSetting(),
          const Divider(),
          _sectionTitle(context, '録画再生 (DTCP-IP)'),
          ListTile(
            title: const Text('DTCP-IP 資格情報'),
            subtitle: Text(
              ref
                  .watch(credentialSummaryProvider)
                  .when(
                    data: (summary) =>
                        summary == null ? '未インポート (再生には資格情報が必要です)' : 'インポート済み',
                    loading: () => '確認中…',
                    error: (_, _) => '読み込みエラー',
                  ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const DtcpCredentialScreen(),
              ),
            ),
          ),
          const Divider(),
          _sectionTitle(context, 'デバッグ'),
          SwitchListTile(
            title: const Text('デバッグモード'),
            subtitle: const Text(
              '診断ログを端末内のファイルに保存します (ステージ遷移・応答コード・所要時間のみ。'
              '資格情報やセッション鍵は記録されません)',
            ),
            value: debugSettings.master,
            onChanged: (value) =>
                ref.read(debugSettingsProvider.notifier).setMaster(value),
          ),
          if (debugSettings.master) ...[
            for (final category in DiagCategory.values)
              SwitchListTile(
                title: Text(diagCategoryLabel(category)),
                value: debugSettings.categories.contains(category),
                onChanged: (value) => ref
                    .read(debugSettingsProvider.notifier)
                    .setCategory(category, value),
              ),
            if (storeDir != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  '保存先: ${storeDir.path}/debug_logs/',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
          // Sharing stays available with the master switch off:
          // the logs that matter are usually already recorded by
          // the time the user comes here to send them (plan 46).
          // Desktop has no share sheet to send them through;
          // there the same slot opens the log folder in the file
          // manager instead (plan 71).
          if (storeDir != null)
            if (isDesktopStorePlatform)
              ListTile(
                leading: const Icon(Icons.folder_open),
                title: const Text('ログフォルダを開く'),
                subtitle: const Text('保存済みの診断ログのフォルダをファイルマネージャで開きます'),
                enabled: !_openingLogFolder,
                onTap: _openingLogFolder ? null : _openLogFolder,
              )
            else
              Builder(
                builder: (tileContext) => ListTile(
                  leading: const Icon(Icons.share),
                  title: const Text('デバッグログを共有'),
                  subtitle: const Text('保存済みの診断ログファイルを共有シートで送ります'),
                  enabled: !_sharingLogs,
                  onTap: _sharingLogs
                      ? null
                      : () => _shareDebugLogs(tileContext),
                ),
              ),
          // The TV edition also writes the logs into
          // Downloads/tmhb-log (plan 142): the TV share sheet
          // offers too few destinations to get a log off the
          // device (plan 140), while Downloads is reachable by
          // adb and file tools without any account or network
          // state.
          if (storeDir != null && isTvVariant(context))
            ListTile(
              leading: const Icon(Icons.save_alt),
              title: const Text('デバッグログを Downloads に書き出す'),
              subtitle: const Text(
                '保存済みの診断ログを Downloads の tmhb-log フォルダに書き出します',
              ),
              enabled: !_exportingLogs,
              onTap: _exportingLogs ? null : _exportDebugLogs,
            ),
          const Divider(),
          _sectionTitle(context, 'おまかせ録画'),
          ListTile(
            title: const Text('おまかせ録画ルール'),
            subtitle: Text(
              autoRecordRules.isEmpty
                  ? 'タイトルやジャンルの条件で自動予約します'
                  : 'ルール ${autoRecordRules.length} 件',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const AutoRecordScreen()),
            ),
          ),
          SwitchListTile(
            title: const Text('おまかせ自動録画'),
            subtitle: const Text('ルールに無い番組も、よく録る傾向から空き時間に自動で録画します'),
            value: autoPickSettings.enabled,
            onChanged: (value) =>
                ref.read(autoPickSettingsProvider.notifier).setEnabled(value),
          ),
          ListTile(
            title: const Text('ランキング'),
            subtitle: const Text('よく録る傾向 ・ おすすめ番組 ・ 自動録画の候補'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const RankingScreen()),
            ),
          ),
          const Divider(),
          // Remote playback (owner request 2026-12-01):
          // the TV edition receives, so its settings carry
          // the pairing PIN a phone pairs with. The phone
          // side's registration tile joins in the same
          // place (remote_cast_screen.dart).
          if (isTvVariant(context)) ...[
            _sectionTitle(context, 'スマホからの再生'),
            const RemoteCastReceiverSection(),
            const Divider(),
          ],
          if (ref.watch(remoteCastSenderEnabledProvider)) ...[
            _sectionTitle(context, 'TV リモコン'),
            ListTile(
              title: const Text('TV の登録'),
              subtitle: Text(
                remoteCastTarget == null
                    ? 'Fire TV の torne mobile HB へ再生を送ります'
                    : '登録済み: ${remoteCastTarget.host}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const RemoteCastTargetScreen(),
                ),
              ),
            ),
            const Divider(),
          ],
          TvFocusAnchor(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '発見にはローカルネットワークへのアクセス許可が必要です (iOS では許可ダイアログが'
                '表示される場合があります)。発見できない環境では手動登録を使ってください。\n\n'
                'torne mobile HB $appVersionLabel',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    );
  }

  /// Shares the recorded debug logs via the OS share sheet
  /// (plan 46). The tile's global rect anchors the iPad popover
  /// presentation; Android ignores it.
  Future<void> _shareDebugLogs(BuildContext tileContext) async {
    final sharer = ref.read(debugLogSharerProvider);
    if (sharer == null || _sharingLogs) return;
    Rect? origin;
    final renderObject = tileContext.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      origin = renderObject.localToGlobal(Offset.zero) & renderObject.size;
    }
    setState(() => _sharingLogs = true);
    try {
      final outcome = await sharer.share(origin: origin);
      ref.read(diagLogProvider)(
        DiagCategory.ui,
        'debug log share: outcome=${outcome.name}',
      );
      if (!mounted) return;
      final message = switch (outcome) {
        DebugLogShareOutcome.noLogs => '共有できるログがありません',
        DebugLogShareOutcome.unsupported => 'このプラットフォームではログを共有できません',
        DebugLogShareOutcome.shared => null,
      };
      if (message != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('ログの共有に失敗しました')));
    } finally {
      if (mounted) setState(() => _sharingLogs = false);
    }
  }

  /// Writes the recorded debug logs into `Downloads/tmhb-log/`
  /// (plan 142), the TV edition's counterpart of the share
  /// action: nothing visibly leaves the device, so the outcome
  /// is always answered with a message — a tap that quietly
  /// does nothing is the failure shape plan 69 taught.
  Future<void> _exportDebugLogs() async {
    final exporter = ref.read(debugLogDownloadsExporterProvider);
    if (exporter == null || _exportingLogs) return;
    setState(() => _exportingLogs = true);
    try {
      final result = await exporter.export();
      ref.read(diagLogProvider)(
        DiagCategory.ui,
        'debug log export: outcome=${result.outcome.name} '
        'count=${result.fileCount} dir=${result.directoryPath}',
      );
      if (!mounted) return;
      final message = switch (result.outcome) {
        DebugLogExportOutcome.exported =>
          'Downloads の tmhb-log フォルダに ${result.fileCount} 件のログを書き出しました',
        DebugLogExportOutcome.noLogs => '書き出せるログがありません',
        DebugLogExportOutcome.unsupported => 'このプラットフォームではログを書き出せません',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      ref.read(diagLogProvider)(DiagCategory.ui, 'debug log export failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('ログの書き出しに失敗しました')));
    } finally {
      if (mounted) setState(() => _exportingLogs = false);
    }
  }

  /// Opens the debug log folder in the desktop file manager
  /// (plan 71), the desktop counterpart of the share action.
  /// Failures are shown, not swallowed: a tap that silently does
  /// nothing is exactly how the picker failure in plan 69
  /// presented itself.
  Future<void> _openLogFolder() async {
    final opener = ref.read(debugLogFolderOpenerProvider);
    if (opener == null || _openingLogFolder) return;
    setState(() => _openingLogFolder = true);
    try {
      final outcome = await opener.open();
      ref.read(diagLogProvider)(
        DiagCategory.ui,
        'debug log folder open: outcome=${outcome.name}',
      );
      if (!mounted) return;
      if (outcome == DebugLogFolderOpenOutcome.unsupported) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('このプラットフォームではログフォルダを開けません')),
        );
      }
    } catch (e) {
      ref.read(diagLogProvider)(
        DiagCategory.ui,
        'debug log folder open failed: $e',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('ログフォルダを開けませんでした')));
    } finally {
      if (mounted) setState(() => _openingLogFolder = false);
    }
  }

  Future<void> _discover() async {
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final found = await ref.read(discoveryServiceProvider).discover();
      if (!mounted) return;
      setState(() {
        _searching = false;
        _found = found;
      });
    } on NasneError catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _searchError = userMessageForError(e);
      });
    }
  }

  Future<void> _registerDevice(NasneDevice device) async {
    setState(() => _registering = true);
    try {
      final registration = await ref
          .read(registrationServiceProvider)
          .register(device);
      await ref.read(registrationsProvider.notifier).add(registration);
      await ref.read(selectedHostProvider.notifier).select(registration.host);
      if (!mounted) return;
      showSnack(context, '登録しました: ${registration.host}');
    } on NasneError catch (e) {
      if (!mounted) return;
      showSnack(context, userMessageForError(e));
    } finally {
      if (mounted) setState(() => _registering = false);
    }
  }

  Future<void> _registerManual() async {
    FocusScope.of(context).unfocus();
    final host = _manualHost.text.trim();
    if (host.isEmpty) {
      showSnack(context, 'アドレスを入力してください');
      return;
    }
    setState(() => _registering = true);
    NasneDevice device;
    try {
      device = await ref
          .read(discoveryServiceProvider)
          .describe(Uri(scheme: 'http', host: host, port: 58888, path: '/'));
    } catch (_) {
      // The description may be unreachable while the device itself is
      // fine; registration re-verifies against the device directly.
      device = NasneDevice.direct(host);
    }
    if (!mounted) return;
    await _registerDevice(device);
  }

  /// Opens the unit's nasne HOME in the external browser
  /// (owner request 2026-11-26). Failures are shown, not
  /// swallowed — the same defensive line as the log actions
  /// above: a tap that silently does nothing reads as a bug.
  Future<void> _openNasneHome(RegisteredNasne reg) async {
    final opener = ref.read(externalBrowserOpenerProvider);
    try {
      final outcome = await opener.open(nasneHomeUri(reg.host));
      ref.read(diagLogProvider)(
        DiagCategory.ui,
        'nasne home open: outcome=${outcome.name} host=${reg.host}',
      );
      if (!mounted) return;
      if (outcome == ExternalBrowserOpenOutcome.unsupported) {
        showSnack(context, 'このプラットフォームではブラウザを開けません');
      }
    } catch (e) {
      ref.read(diagLogProvider)(DiagCategory.ui, 'nasne home open failed: $e');
      if (!mounted) return;
      showSnack(context, 'nasne HOME を開けませんでした');
    }
  }

  Future<void> _onRegistrationAction(String action, RegisteredNasne reg) async {
    switch (action) {
      case 'select':
        await ref.read(selectedHostProvider.notifier).select(reg.host);
      case 'verify':
        try {
          final ok = await ref.read(registrationServiceProvider).verify(reg);
          if (!mounted) return;
          showSnack(
            context,
            ok ? '検証 OK: ${reg.host}' : '検証に失敗しました: ${reg.host}',
          );
        } on NasneError catch (e) {
          if (!mounted) return;
          showSnack(context, userMessageForError(e));
        }
      case 'home':
        await _openNasneHome(reg);
      case 'remove':
        final ok = await confirmDialog(
          context,
          title: '登録を解除',
          message: '${reg.friendlyName} (${reg.host}) の登録を解除しますか？',
          confirmLabel: '解除',
        );
        if (!ok) return;
        await ref.read(registrationsProvider.notifier).remove(reg.host);
        if (ref.read(selectedHostProvider) == reg.host) {
          await ref.read(selectedHostProvider.notifier).select(null);
        }
        if (!mounted) return;
        showSnack(context, '登録を解除しました');
    }
  }
}

/// The playback buffer choice (plan 126): how much content
/// the playback path banks ahead of the play position, as a
/// segmented choice mirroring the quality choice above.
/// Seconds are the unit a viewer can reason about; the
/// conversion to per-layer byte caps lives in
/// core/playback_buffer.dart. The standard segment keeps the
/// long-standing caps (see the policy file).
class PlaybackBufferSetting extends ConsumerWidget {
  const PlaybackBufferSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('再生バッファ', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: [
              for (final seconds in playbackBufferChoicesSeconds)
                ButtonSegment(
                  value: seconds,
                  label: Text(
                    seconds == playbackBufferStandardSeconds
                        ? '標準'
                        : '$seconds 秒',
                  ),
                ),
            ],
            selected: {ref.watch(playbackBufferProvider)},
            onSelectionChanged: (selection) =>
                ref.read(playbackBufferProvider.notifier).set(selection.first),
          ),
          const SizedBox(height: 8),
          Text(
            '再生位置より先の内容をためておく量です。回線が不安定な環境では、'
            '大きくすると途切れにくくなります。大きくするほどメモリの使用量が増えます。'
            '次の再生から反映されます。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// The video decode mode choice (plan 139): how much of the
/// video decoding mpv may hand to the device's hardware
/// decoder (see player_hwdec_policy.dart for the modes and
/// the failure they answer). Shown on Android and the
/// desktop builds — the settings screen gates it — where
/// the hardware paths this steers live. The tile shows the
/// mode in force; tapping opens the picker dialog.
class VideoHwdecSetting extends ConsumerWidget {
  const VideoHwdecSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(videoHwdecModeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('映像デコード方式', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(mode.shortLabel),
            subtitle: Text(mode.description),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pickMode(context, ref, mode),
          ),
          const SizedBox(height: 8),
          Text(
            '元画質 (DR) で映像が出ない端末では、「MPEG-2 のみソフトウェア」で'
            '改善することがあります。次の再生から反映されます。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Future<void> _pickMode(
    BuildContext context,
    WidgetRef ref,
    VideoHwdecMode current,
  ) async {
    final picked = await showDialog<VideoHwdecMode>(
      context: context,
      builder: (context) {
        // TV: the mode in force takes focus as the dialog
        // opens — the picker's primary position — so the
        // D-pad starts inside the dialog instead of staying
        // on the screen behind it (plan 134).
        final tv = isTvVariant(context);
        return AlertDialog(
          title: const Text('映像デコード方式'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: VideoHwdecMode.values.length,
              itemBuilder: (context, index) {
                final mode = VideoHwdecMode.values[index];
                return ListTile(
                  autofocus: tv && mode == current,
                  leading: Icon(
                    mode == current
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  title: Text(mode.shortLabel),
                  subtitle: Text(mode.description),
                  onTap: () => Navigator.pop(context, mode),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('キャンセル'),
            ),
          ],
        );
      },
    );
    if (picked != null && picked != current) {
      await ref.read(videoHwdecModeProvider.notifier).set(picked);
    }
  }
}

/// The volume boost choice: how far past the usual 100%
/// a playback starts (see player_volume_policy.dart for
/// the levels and why the reach past 100% lives in this
/// setting rather than in the player's own controls).
/// Shown on Android and the desktop builds — the settings
/// screen gates it. The tile shows the level in force;
/// tapping opens the picker dialog.
class VolumeBoostSetting extends ConsumerWidget {
  const VolumeBoostSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boost = ref.watch(volumeBoostProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('音量ブースト', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(boost.shortLabel),
            subtitle: Text(boost.description),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pickBoost(context, ref, boost),
          ),
          const SizedBox(height: 8),
          Text(
            '5.1ch の映画など、音が極端に小さい録画向けです。'
            '引き上げるのは再生開始時の音量だけで、'
            'プレイヤーの音量操作は従来通り 100% までです。'
            '次の再生から反映されます。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Future<void> _pickBoost(
    BuildContext context,
    WidgetRef ref,
    VolumeBoost current,
  ) async {
    final picked = await showDialog<VolumeBoost>(
      context: context,
      builder: (context) {
        // TV: the level in force takes focus as the dialog
        // opens, as in the decode mode picker (plan 134).
        final tv = isTvVariant(context);
        return AlertDialog(
          title: const Text('音量ブースト'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: VolumeBoost.values.length,
              itemBuilder: (context, index) {
                final boost = VolumeBoost.values[index];
                return ListTile(
                  autofocus: tv && boost == current,
                  leading: Icon(
                    boost == current
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  title: Text(boost.shortLabel),
                  subtitle: Text(boost.description),
                  onTap: () => Navigator.pop(context, boost),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('キャンセル'),
            ),
          ],
        );
      },
    );
    if (picked != null && picked != current) {
      await ref.read(volumeBoostProvider.notifier).set(picked);
    }
  }
}

/// The dialogue enhancement toggle: whether playback
/// runs the speech-band equalizer chain, which cuts
/// the low-mid body and lifts the presence band so
/// dialogue stands out from the music (see
/// player_dialogue_policy.dart for the filter, the
/// bundled-build survey behind its choice, and the
/// failure it answers). Shown on Android and the
/// desktop builds — the settings screen gates it. A
/// plain switch: the filter is either in the audio
/// chain or not.
class DialogueEnhanceSetting extends ConsumerWidget {
  const DialogueEnhanceSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(dialogueEnhanceProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('セリフを聞きやすく', style: Theme.of(context).textTheme.titleSmall),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('音響フィルタを有効にする'),
            value: enabled,
            onChanged: (value) =>
                ref.read(dialogueEnhanceProvider.notifier).set(value),
          ),
          const SizedBox(height: 8),
          Text(
            '映画などで、音楽は聞こえるのにセリフが小さいときに、'
            '声の帯域を持ち上げて聞き取りやすくします。'
            '効果は作品によって異なり、音楽の厚みは少し抑えられます。'
            '同梱の再生エンジンでフィルタが使えない場合は、'
            '再生は通常どおり始まり、このフィルタだけが効きません。'
            '音量ブーストと併用できます。次の再生から反映されます。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// The startup screen choice (owner request, 2026-12-02):
/// which tab a cold start opens on (see
/// startup_screen_policy.dart for the choices and how
/// the choice reaches the first tab). The tile shows
/// the choice in force; tapping opens the picker
/// dialog. Changing the choice never moves the tab on
/// screen — it applies from the next launch, which the
/// tile's subtitle says.
class StartupScreenSetting extends ConsumerWidget {
  const StartupScreenSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final screen = ref.watch(startupScreenProvider);
    return ListTile(
      title: const Text('起動時に開く画面'),
      subtitle: Text('現在：${screen.label}（次回起動時から反映されます）'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _pickScreen(context, ref, screen),
    );
  }

  Future<void> _pickScreen(
    BuildContext context,
    WidgetRef ref,
    StartupScreen current,
  ) async {
    final picked = await showDialog<StartupScreen>(
      context: context,
      builder: (context) {
        // TV: the choice in force takes focus as the
        // dialog opens, as in the decode mode picker
        // (plan 134).
        final tv = isTvVariant(context);
        return AlertDialog(
          title: const Text('起動時に開く画面'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: StartupScreen.values.length,
              itemBuilder: (context, index) {
                final screen = StartupScreen.values[index];
                return ListTile(
                  autofocus: tv && screen == current,
                  leading: Icon(
                    screen == current
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  title: Text(screen.label),
                  onTap: () => Navigator.pop(context, screen),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('キャンセル'),
            ),
          ],
        );
      },
    );
    if (picked != null && picked != current) {
      await ref.read(startupScreenProvider.notifier).select(picked);
    }
  }
}
