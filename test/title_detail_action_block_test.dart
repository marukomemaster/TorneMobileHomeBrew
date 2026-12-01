/// The title detail's action block (owner request
/// 2026-11-29): the play button, the delete button and
/// the playback quality choice sit directly under the
/// heading instead of closing the page below every
/// field and description, so playback is reachable
/// without scrolling the page (on the TV, without
/// walking the remote down the whole detail). Inside
/// the block the order is play, TVで再生 (where shown),
/// delete, and the quality choice last (owner request
/// 2026-12-01, numbered on the remote-cast preview).
/// The metadata fields follow below the block. The view
/// is one shared widget, so the order holds on every
/// variant.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/app/variant.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/titles_screen.dart';

const _reg = RegisteredNasne(
  host: '192.0.2.1',
  udn: 'uuid:test',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

final _title = RecordedTitle(
  id: '1',
  title: 'テスト番組',
  scheduledStart: DateTime.parse('2026-11-28T09:29:00+09:00'),
  scheduledDurationSeconds: 30 * 60,
  channelName: 'NHK総合1・札幌',
  genre: 'ニュース',
  description: '番組の概要テキスト。',
  res: const [
    TitleRes(url: 'http://unit/dr', protocolInfo: 'http-get', quality: 'dr'),
    TitleRes(
      url: 'http://unit/mobile',
      protocolInfo: 'http-get',
      quality: 'mobile',
    ),
  ],
);

Future<void> _pumpDetail(
  WidgetTester tester, {
  required AppVariant variant,
  required Size size,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appVariantProvider.overrideWithValue(variant),
        titleThumbnailProvider.overrideWith((ref, key) async => null),
        channelsProvider.overrideWith((ref, reg) async => <Channel>[]),
        credentialSummaryProvider.overrideWith((ref) async => null),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: TitleDetailView(reg: _reg, title: _title),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

double _top(WidgetTester tester, Finder finder) => tester.getTopLeft(finder).dy;

void main() {
  testWidgets('on TV the block sits under the heading, in the order '
      'play, delete, quality, above every field', (tester) async {
    await _pumpDetail(
      tester,
      variant: AppVariant.tv,
      size: const Size(1920, 1080),
    );

    final play = find.widgetWithText(FilledButton, '再生');
    expect(play, findsOneWidget);
    final qualityTop = _top(tester, find.text('再生画質'));
    final playTop = _top(tester, play);
    final deleteTop = _top(tester, find.text('このタイトルを削除'));
    final firstFieldTop = _top(tester, find.text('録画日時'));

    expect(playTop, lessThan(deleteTop));
    expect(deleteTop, lessThan(qualityTop));
    expect(qualityTop, lessThan(firstFieldTop));
    // The whole block is on the first screen: no scroll
    // stands between the viewer and playback.
    expect(qualityTop, lessThan(1080));
  });

  testWidgets('the D-pad reaches play within a few steps of the '
      'heading', (tester) async {
    await _pumpDetail(
      tester,
      variant: AppVariant.tv,
      size: const Size(1920, 1080),
    );

    // Seed focus on the heading anchor (the detail's
    // first traversal stop on TV), then walk down.
    final heading = find.text('テスト番組');
    Focus.of(tester.element(heading)).requestFocus();
    await tester.pump();

    final playRect = tester.getRect(find.widgetWithText(FilledButton, '再生'));
    var reached = false;
    for (var i = 0; i < 4 && !reached; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      final focusContext = FocusManager.instance.primaryFocus?.context;
      final box = focusContext?.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        reached = playRect.contains(
          box.localToGlobal(box.size.center(Offset.zero)),
        );
      }
    }
    expect(reached, isTrue, reason: 'play never took D-pad focus');
  });

  testWidgets('the standard variant shares the order — the block is '
      'the shared layout\'s, not a TV fork', (tester) async {
    await _pumpDetail(
      tester,
      variant: AppVariant.standard,
      size: const Size(390, 844),
    );

    final playTop = _top(tester, find.widgetWithText(FilledButton, '再生'));
    final deleteTop = _top(tester, find.text('このタイトルを削除'));
    final qualityTop = _top(tester, find.text('再生画質'));
    final firstFieldTop = _top(tester, find.text('録画日時'));
    expect(playTop, lessThan(deleteTop));
    expect(deleteTop, lessThan(qualityTop));
    expect(qualityTop, lessThan(firstFieldTop));
  });
}
