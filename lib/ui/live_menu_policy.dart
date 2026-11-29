/// Which actions the live channel menu offers for one
/// channel, and in what order (owner request 2026-11-29:
/// a right click or a long press on the TV視聴 screen —
/// on a channel row, and on the channel detail pane —
/// offers 視聴する / 録画 for the programme now on air,
/// the way the programme guide's tile menu does).
///
/// 視聴する is always offered: it is the detail pane's
/// own 視聴 button, which starts viewing whatever the
/// channel carries and reports an unplayable channel
/// itself, so the menu never has a reason to hide it —
/// and with it always present, the menu always opens.
///
/// 録画 is offered only while a programme is on air on
/// the channel and the channel can be resolved in the
/// programme guide at all: the record action resolves
/// the on-air event in the guide (see live_screen.dart),
/// so a channel without its full broadcast identity, or
/// on a band the guide does not cover, has nothing the
/// action could reserve, and a programme that has not
/// started or has already ended is not the on-air
/// programme the item names. The span test is the
/// guide's own (start <= now < end, see onAirEvent in
/// player_record_policy.dart), judged on the programme
/// times the live list's snapshot carries — the same
/// times the detail pane shows as 放送時間. A snapshot
/// that has gone stale can still offer the item for a
/// programme the guide has moved past; the record run
/// then resolves nothing and reports 番組情報を取得でき
/// ませんでした, the player's own outcome for that case.
library;

/// One action in the live channel menu. The declaration
/// order is the menu's display order.
enum LiveMenuAction {
  /// Starts viewing the channel: the detail pane's 視聴
  /// button on the detail, the list's double-click start
  /// on a channel row.
  watch,

  /// Reserves the programme now on air on the channel,
  /// through the guide's shared create (recordGuideEvent,
  /// driven as the live player's record action drives it).
  record,
}

/// The menu's actions for a channel whose current
/// programme runs [programStart]–[programEnd] (either
/// null when the listing carried no programme times), at
/// instant [now]; [canRecord] says the channel can be
/// resolved in the programme guide (its band has a guide
/// side and it carries its full broadcast identity).
List<LiveMenuAction> liveMenuActions({
  required DateTime? programStart,
  required DateTime? programEnd,
  required DateTime now,
  required bool canRecord,
}) {
  final onAir =
      programStart != null &&
      programEnd != null &&
      !programStart.isAfter(now) &&
      programEnd.isAfter(now);
  return [
    LiveMenuAction.watch,
    if (canRecord && onAir) LiveMenuAction.record,
  ];
}
