import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../domain/idr_formatters.dart';
import '../domain/ledger_engine.dart';
import '../domain/models.dart';
import '../domain/wib_clock.dart';

/// Android 16 / HyperOS 3.1 Local Notification Engine (`MASTER_SPEC_V3.md` Section 4.2).
/// Strictly 4 channels, `Asia/Jakarta` WIB timezone, `AndroidScheduleMode.inexactAllowWhileIdle`.
class NaivesNotificationService {
  NaivesNotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    WibClock? clock,
    this.enabledForPlatform = true,
  })  : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _clock = clock ?? WibClock();

  final FlutterLocalNotificationsPlugin _plugin;
  final WibClock _clock;
  final bool enabledForPlatform;

  bool _initialized = false;
  ValueChanged<String>? _onPayloadTap;

  // Strictly 4 channels from MASTER_SPEC_V3.md Section 4.2
  static const String channelCcDue = 'naives_cc_due';
  static const String channelWeeklyTrace = 'naives_weekly_trace';
  static const String channelMonthlyClose = 'naives_monthly_close';
  static const String channelAnomaly = 'naives_pace_anomaly';

  static const int idWeeklyTrace = 2001;
  static const int idMonthlyCloseDay1 = 3001;
  static const int idMonthlyCloseDay3 = 3003;
  static const int idPaceAnomaly = 4001;
  static const int idFlipAnomaly = 4002;

  Future<void> init({ValueChanged<String>? onPayloadTap}) async {
    _onPayloadTap = onPayloadTap;
    if (!enabledForPlatform || kIsWeb || _initialized) return;
    try {
      tz_data.initializeTimeZones();
      String tzName = 'Asia/Jakarta';
      try {
        final info = await FlutterTimezone.getLocalTimezone();
        if (info.identifier.isNotEmpty) tzName = info.identifier;
      } catch (_) {
        tzName = 'Asia/Jakarta';
      }
      try {
        tz.setLocalLocation(tz.getLocation(tzName));
      } catch (_) {
        tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
      }

      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const settings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
        macOS: darwinInit,
      );
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (resp) {
          final payload = resp.payload;
          if (payload != null && payload.isNotEmpty) {
            _onPayloadTap?.call(payload);
          }
        },
      );
      _initialized = true;
    } catch (_) {
      // Safe no-op in headless/test environments.
    }
  }

  Future<bool> requestPermission() async {
    if (!enabledForPlatform || kIsWeb) return false;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await android?.requestNotificationsPermission();
      return granted ?? true;
    } catch (_) {
      return false;
    }
  }

  /// Reconciles all scheduled reminders against current books (safe to call on startup & saves).
  Future<void> syncSchedules({
    required NaivesLedgerSnapshot snapshot,
    required LedgerComputation computed,
  }) async {
    if (!enabledForPlatform || kIsWeb || !_initialized) return;
    if (!snapshot.settings.notificationsEnabled) {
      try {
        await _plugin.cancelAll();
      } catch (_) {}
      return;
    }

    try {
      final wib = tz.getLocation('Asia/Jakarta');
      final now = tz.TZDateTime.now(wib);

      // 1. Credit Card Due Guard (H-5, H-2, H-0 at 09:00 WIB) — auto-silenced if paid in full!
      var ccIndex = 0;
      for (final acc in snapshot.accounts) {
        if (acc.accountType != AccountType.cc || acc.isArchived) continue;
        final dueDay = acc.dueDay;
        if (dueDay == null) continue;
        final pos = computed.positions[acc.id];
        final dueAmt = acc.statementDay != null
            ? (pos?.billedDueIdr ?? 0)
            : (pos?.statementDebtIdr ?? 0);
        final baseId = 1000 + ccIndex * 10;
        ccIndex++;

        if (dueAmt <= 0) {
          await _plugin.cancel(id: baseId + 0);
          await _plugin.cancel(id: baseId + 2);
          await _plugin.cancel(id: baseId + 5);
          continue;
        }

        // Next due date in Asia/Jakarta (prefer exact cycle currentDueDateIso).
        final isoDue = pos?.currentDueDateIso;
        final parsedIsoDue =
            isoDue != null && isoDue.length >= 10 ? DateTime.tryParse(isoDue) : null;
        final tz.TZDateTime dueDt;
        if (parsedIsoDue != null) {
          dueDt = tz.TZDateTime(
            wib,
            parsedIsoDue.year,
            parsedIsoDue.month,
            parsedIsoDue.day,
            9,
            0,
          );
        } else {
          var targetYear = now.year;
          var targetMonth = now.month;
          if (now.day > dueDay) {
            targetMonth++;
            if (targetMonth > 12) {
              targetMonth = 1;
              targetYear++;
            }
          }
          final clampedDue = dueDay.clamp(
            1,
            WibClock.daysInMonth(
              '$targetYear-${targetMonth.toString().padLeft(2, '0')}',
            ),
          );
          dueDt = tz.TZDateTime(wib, targetYear, targetMonth, clampedDue, 9, 0);
        }

        for (final offset in const [5, 2, 0]) {
          final fireDt = dueDt.subtract(Duration(days: offset));
          if (fireDt.isAfter(now)) {
            await _plugin.zonedSchedule(
              id: baseId + offset,
              title: offset == 0
                  ? '${acc.name} Due Today!'
                  : '${acc.name} due in $offset day(s)',
              body: isoDue != null
                  ? 'Statement bill ${IdrFormatters.formatRp(dueAmt)} due $isoDue. Tap to settle via Pay CC.'
                  : 'Statement bill ${IdrFormatters.formatRp(dueAmt)}. Tap to settle via Pay CC.',
              scheduledDate: fireDt,
              notificationDetails: const NotificationDetails(
                android: AndroidNotificationDetails(
                  channelCcDue,
                  'Credit Card Due Guard',
                  channelDescription: 'H-5, H-2, and H-0 CC payment reminders',
                  importance: Importance.high,
                  priority: Priority.high,
                ),
                iOS: DarwinNotificationDetails(),
              ),
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              payload: 'pay_cc:${acc.id}',
            );
          }
        }
      }

      // 2. Weekly Trace Ritual — Every Sunday at 19:30 WIB.
      var nextSunday = tz.TZDateTime(wib, now.year, now.month, now.day, 19, 30);
      while (nextSunday.weekday != DateTime.sunday || !nextSunday.isAfter(now)) {
        nextSunday = nextSunday.add(const Duration(days: 1));
      }
      await _plugin.zonedSchedule(
        id: idWeeklyTrace,
        title: 'Weekly Trace Ritual (Sunday WIB)',
        body: 'Review untraced days, Flip clearing rail, and top 3 categories vs pace.',
        scheduledDate: nextSunday,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            channelWeeklyTrace,
            'Weekly Trace Ritual',
            channelDescription: 'Sunday 19:30 WIB reconciliation ritual',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        payload: 'weekly_audit',
      );

      // 3. Monthly Closing Bell — 1st of month at 08:30 WIB (+ follow-up on 3rd if still open).
      final nextMonthYm = WibClock.shiftYm(_clock.currentYm(), 1);
      final parts = nextMonthYm.split('-');
      final ny = int.parse(parts[0]);
      final nm = int.parse(parts[1]);
      final firstNext = tz.TZDateTime(wib, ny, nm, 1, 8, 30);
      await _plugin.zonedSchedule(
        id: idMonthlyCloseDay1,
        title: 'Monthly Closing Bell',
        body: 'Run your 5-minute Monthly Closing Wizard and stamp your Net Worth scorecard.',
        scheduledDate: firstNext,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            channelMonthlyClose,
            'Monthly Closing Bell',
            channelDescription: '1st and 3rd of month closing reminders',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'monthly_close',
      );

      final prevYm = WibClock.shiftYm(_clock.currentYm(), -1);
      final prevClosed = snapshot.monthlyClosings
          .any((c) => c.periodYm == prevYm && c.isLocked);
      final thirdThisMonth = tz.TZDateTime(wib, now.year, now.month, 3, 8, 30);
      if (!prevClosed && thirdThisMonth.isAfter(now)) {
        await _plugin.zonedSchedule(
          id: idMonthlyCloseDay3,
          title: 'Monthly Close Still Open ($prevYm)',
          body: 'Finish reconciling and lock $prevYm in Tools -> Close.',
          scheduledDate: thirdThisMonth,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              channelMonthlyClose,
              'Monthly Closing Bell',
              channelDescription: '1st and 3rd of month closing reminders',
              importance: Importance.defaultImportance,
            ),
            iOS: DarwinNotificationDetails(),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'monthly_close',
        );
      } else {
        await _plugin.cancel(id: idMonthlyCloseDay3);
      }
    } catch (_) {
      // Never crash app on notification scheduling error.
    }
  }

  /// 4. Pace & Flip Anomaly Guard — fires locally on save if a category crosses 85% cap
  /// before day 20 or Flip Clearing stays non-zero.
  Future<void> checkAndFireAnomalies({
    required NaivesLedgerSnapshot snapshot,
    required LedgerComputation computed,
  }) async {
    if (!enabledForPlatform || kIsWeb || !_initialized) return;
    if (!snapshot.settings.notificationsEnabled) return;

    try {
      final dom = _clock.dayOfMonth();
      if (dom < 20) {
        for (final cat in snapshot.categories) {
          final cap = cat.monthlyBudgetIdr;
          if (cap == null || cap <= 0) continue;
          final spent = computed.categorySpendIdr[cat.id] ?? 0;
          if (spent * 100 >= cap * 85) {
            final pct = ((spent * 100) / cap).round();
            await _plugin.show(
              id: idPaceAnomaly,
              title: '${cat.emoticon} ${cat.name} Pace Alert ($pct%)',
              body:
                  'Spent ${IdrFormatters.formatCompactRp(spent)} of ${IdrFormatters.formatCompactRp(cap)} before day 20.',
              notificationDetails: const NotificationDetails(
                android: AndroidNotificationDetails(
                  channelAnomaly,
                  'Pace & Flip Anomaly Guard',
                  channelDescription: 'Category budget pace and Flip clearing alerts',
                  importance: Importance.defaultImportance,
                ),
                iOS: DarwinNotificationDetails(),
              ),
              payload: 'overview',
            );
            break;
          }
        }
      }

      if (computed.flipClearingBalanceIdr != 0) {
        await _plugin.show(
          id: idFlipAnomaly,
          title: 'Flip Clearing Rail Non-Zero',
          body:
              'Balance is ${IdrFormatters.formatRp(computed.flipClearingBalanceIdr)}. Finish the clearing transfer leg.',
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              channelAnomaly,
              'Pace & Flip Anomaly Guard',
              channelDescription: 'Category budget pace and Flip clearing alerts',
              importance: Importance.high,
            ),
            iOS: DarwinNotificationDetails(),
          ),
          payload: 'reconcile:flip',
        );
      }
    } catch (_) {}
  }

  Future<void> sendTestReminder() async {
    if (!enabledForPlatform || kIsWeb || !_initialized) return;
    try {
      await _plugin.show(
        id: 9001,
        title: 'naives accountant • Notifications Active',
        body: 'Xiaomi 15T WIB reminders ready (CC Due Guard, Sunday Trace, Monthly Close).',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            channelWeeklyTrace,
            'Weekly Trace Ritual',
            channelDescription: 'Test notification for HyperOS 3.1 verification',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        payload: 'overview',
      );
    } catch (_) {}
  }
}
