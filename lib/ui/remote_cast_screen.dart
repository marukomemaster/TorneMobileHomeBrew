/// Settings surfaces for remote playback (owner request
/// 2026-12-01): on the TV, the pairing section that shows
/// the PIN a phone pairs with; on the phone, the screen
/// that registers a TV. The send actions on the detail
/// screens live here too, as shared helpers.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/remote_cast_client.dart';
import '../app/remote_cast_providers.dart';
import '../core/core.dart';
import 'tv_focus.dart';
import 'widgets.dart';

/// The TV edition's settings section for receiving cast
/// commands: the pairing PIN (large, to be read across
/// the room), the pairing state, the reset that unpairs
/// the phone and rotates the PIN, and the resident-mode
/// toggle that keeps the receiver alive after the viewer
/// leaves the app (app/resident_service.dart).
///
/// The PIN is generated when the section first opens if
/// none exists — the receiver server generates it on a
/// pair attempt too, so this section is a display, not a
/// gate.
class RemoteCastReceiverSection extends ConsumerStatefulWidget {
  const RemoteCastReceiverSection({super.key});

  @override
  ConsumerState<RemoteCastReceiverSection> createState() =>
      _RemoteCastReceiverSectionState();
}

class _RemoteCastReceiverSectionState
    extends ConsumerState<RemoteCastReceiverSection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(ref.read(remoteCastPairingProvider.notifier).ensurePin());
    });
  }

  @override
  Widget build(BuildContext context) {
    final pairing = ref.watch(remoteCastPairingProvider);
    final resident = ref.watch(remoteCastResidentProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          title: const Text('ペアリング PIN'),
          subtitle: Text(
            pairing.paired
                ? 'スマホとペアリング済みです'
                : 'スマホの「TV リモコン」設定でこの PIN を入力してください',
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            pairing.pin ?? '------',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.bold,
              letterSpacing: 8,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            resident
                ? '常駐モードが ON の間は、ホームに戻ってもスマホからの再生リクエストを'
                      '受け付けます。テレビを再起動した後は、一度このアプリを開くと常駐を再開します。'
                : 'このアプリを開いている間、スマホからの再生リクエストを受け付けます。'
                      'アプリを終了していると受け付けられません。',
          ),
        ),
        SwitchListTile(
          title: const Text('常駐モード'),
          subtitle: const Text(
            'ホームに戻ってもスマホからの再生リクエストを待ち続けます',
          ),
          value: resident,
          onChanged: (value) => ref
              .read(remoteCastResidentProvider.notifier)
              .setEnabled(value),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: () => _resetPairing(context),
              child: const Text('ペアリングをリセット'),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _resetPairing(BuildContext context) async {
    final confirmed = await confirmDialog(
      context,
      title: 'ペアリングをリセット',
      message: 'ペアリングを解除し、PIN を作り直します。スマホ側では新しい PIN で登録し直してください。',
      confirmLabel: 'リセット',
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(remoteCastPairingProvider.notifier).resetPairing();
    if (context.mounted) showSnack(context, 'ペアリングをリセットしました');
  }
}

/// What the phone tells the viewer about a send outcome.
/// A cast send never fails silently (the owner's one
/// hard requirement for the sender): every outcome —
/// accepted, refused with a kind, unreachable — has its
/// sentence, and the refusal kinds name what to do next
/// where there is a next step.
String remoteCastSendResultMessage(
  RemoteCastSendOutcome outcome, {
  required bool isStop,
}) {
  if (outcome.ok) {
    return isStop ? 'TV の再生を停止しました' : 'TV へ送信しました';
  }
  if (outcome.unreachable) {
    return 'TV に届きませんでした（TV 側でアプリが起動しているか、住所が正しいか確認してください）';
  }
  return switch (outcome.error) {
    RemoteCastError.unauthorized =>
      'TV が受け付けませんでした（ペアリングが切れている可能性があります。TV を登録し直してください）',
    RemoteCastError.unitNotFound => 'TV 側にこの nasne が登録されていません',
    RemoteCastError.titleNotFound => 'TV 側でタイトルが見つかりませんでした',
    RemoteCastError.channelNotFound => 'TV 側でチャンネルが見つかりませんでした',
    _ => 'TV への送信に失敗しました',
  };
}

/// What the phone tells the viewer about a failed pair
/// attempt, on the registration screen.
String remoteCastPairFailureMessage(RemoteCastPairOutcome outcome) {
  if (outcome.unreachable) {
    return 'TV に届きませんでした（TV 側でアプリが起動しているか、住所が正しいか確認してください）';
  }
  return switch (outcome.error) {
    RemoteCastError.pinMismatch => 'PIN が違います。TV の設定画面に表示されている PIN を確認してください',
    RemoteCastError.pairLocked => 'PIN の入力が続けて間違ったため、しばらくペアリングできません。少し待ってから試してください',
    _ => '登録に失敗しました',
  };
}

/// Sends [command] to the registered TV and reports the
/// outcome with a snack. Shared by the detail screens'
/// TVで再生 buttons and the registration screen's stop
/// button, so every sender surface reports alike.
Future<void> sendRemoteCastCommand(
  BuildContext context,
  WidgetRef ref,
  RemoteCastCommand command,
) async {
  final target = ref.read(remoteCastTargetProvider);
  if (target == null) {
    showSnack(context, 'TV が登録されていません（設定の「TV リモコン」から登録してください）');
    return;
  }
  final outcome = await ref
      .read(remoteCastClientProvider)
      .send(tvHost: target.host, token: target.token, command: command);
  if (!context.mounted) return;
  showSnack(
    context,
    remoteCastSendResultMessage(
      outcome,
      isStop: command.type == RemoteCastCommandType.stop,
    ),
  );
}

/// The phone side's TV registration screen: pair a TV by
/// its address and the PIN its settings show, then keep
/// the registration — check the connection, stop the
/// TV's playback, or unregister.
class RemoteCastTargetScreen extends ConsumerStatefulWidget {
  const RemoteCastTargetScreen({super.key});

  @override
  ConsumerState<RemoteCastTargetScreen> createState() =>
      _RemoteCastTargetScreenState();
}

class _RemoteCastTargetScreenState
    extends ConsumerState<RemoteCastTargetScreen> {
  final _host = TextEditingController();
  final _pin = TextEditingController();
  bool _busy = false;
  String? _errorText;
  String? _checkText;

  @override
  void dispose() {
    _host.dispose();
    _pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final target = ref.watch(remoteCastTargetProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('TV リモコン')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          const Text(
            'スマホで選んだ録画やチャンネルを、Fire TV の torne mobile HB で再生します。'
            'TV 側ではアプリを開いておいてください（終了していると受け付けられません）。',
          ),
          const SizedBox(height: 24),
          if (target == null) ...[
            AppTextField(
              controller: _host,
              decoration: const InputDecoration(
                labelText: 'TV の IP アドレス',
                hintText: '192.168.11.20',
              ),
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            AppTextField(
              controller: _pin,
              decoration: const InputDecoration(
                labelText: 'ペアリング PIN',
                hintText: 'TV の設定画面「スマホからの再生」に表示されます',
              ),
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy ? null : _register,
              icon: const Icon(Icons.tv_outlined),
              label: const Text('登録'),
            ),
          ] else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.tv),
              title: const Text('登録済みの TV'),
              subtitle: Text(target.host),
            ),
            if (_checkText != null) ...[
              const SizedBox(height: 4),
              Text(_checkText!),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _check,
              icon: const Icon(Icons.network_check),
              label: const Text('接続を確認'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => sendRemoteCastCommand(
                      context,
                      ref,
                      const RemoteCastCommand.stop(),
                    ),
              icon: const Icon(Icons.stop),
              label: const Text('TV の再生を停止'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _unregister,
              icon: Icon(
                Icons.delete_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              label: Text(
                '登録を解除',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _register() async {
    final host = _host.text.trim();
    final pin = _pin.text.trim();
    if (host.isEmpty) {
      setState(() => _errorText = 'TV の IP アドレスを入力してください');
      return;
    }
    if (!isRemoteCastPinFormat(pin)) {
      setState(() => _errorText = 'PIN は6桁の数字で入力してください');
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final outcome = await ref
          .read(remoteCastClientProvider)
          .pair(tvHost: host, pin: pin);
      if (!mounted) return;
      if (outcome.ok) {
        await ref
            .read(remoteCastTargetProvider.notifier)
            .register(RemoteCastTarget(host: host, token: outcome.token!));
        if (mounted) showSnack(context, 'TV を登録しました');
      } else {
        setState(() => _errorText = remoteCastPairFailureMessage(outcome));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() async {
    final target = ref.read(remoteCastTargetProvider);
    if (target == null) return;
    setState(() {
      _busy = true;
      _checkText = null;
    });
    try {
      final result = await ref
          .read(remoteCastClientProvider)
          .checkPaired(tvHost: target.host, token: target.token);
      if (!mounted) return;
      setState(
        () => _checkText = switch (result) {
          true => '接続できました',
          false => 'TV が受け付けませんでした（ペアリングが切れている可能性があります。登録し直してください）',
          null => 'TV に届きませんでした（TV 側でアプリが起動しているか確認してください）',
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unregister() async {
    await ref.read(remoteCastTargetProvider.notifier).clear();
    if (mounted) showSnack(context, 'TV の登録を解除しました');
  }
}
