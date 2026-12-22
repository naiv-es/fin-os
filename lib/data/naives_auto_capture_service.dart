import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/csv_dedupe_engine.dart';
import '../domain/models.dart';
import '../domain/wib_clock.dart';

typedef OnCapturedAlertCallback = Future<void> Function(
  ParsedNotificationAlert alert,
);

/// Milestone 4 — Opt-In On-Device Android `NotificationListenerService` bridge.
/// Whitelisted strictly to Indonesian banking & e-wallet packages.
/// NEVER auto-posts to ledger; strictly routes to `pending_captures` approval queue.
/// Turning `enabled = false` leaves the entire app 100% functional.
class NaivesAutoCaptureService {
  NaivesAutoCaptureService({WibClock? clock}) : _clock = clock ?? WibClock();

  static const MethodChannel _channel =
      MethodChannel('com.naives.accountant/auto_capture');

  final WibClock _clock;
  bool _attached = false;

  void attach({
    required bool enabled,
    required List<CategoryItem> Function() getCategories,
    required OnCapturedAlertCallback onAlert,
  }) {
    if (!enabled) {
      if (_attached) {
        _channel.setMethodCallHandler(null);
        _attached = false;
      }
      return;
    }

    _attached = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onBankNotification') {
        final args = Map<String, dynamic>.from(
          call.arguments as Map? ?? const {},
        );
        final pkg = (args['package'] as String? ?? '').trim();
        final title = (args['title'] as String? ?? '').trim();
        final body = (args['body'] as String? ?? '').trim();
        final parsed = CsvDedupeEngine.parseNotificationAlert(
          sourcePackage: pkg,
          rawTitle: title,
          rawBody: body,
          categories: getCategories(),
          clock: _clock,
        );
        if (parsed != null) {
          await onAlert(parsed);
        }
      }
    });
  }

  /// Checks whether Android Notification Listener access has been granted by the user.
  Future<bool> isListenerPermissionGranted() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final res = await _channel.invokeMethod<bool>('isListenerEnabled');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens Android Notification Listener settings (for HyperOS / Android 16 opt-in setup).
  Future<void> openNotificationListenerSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('openListenerSettings');
    } catch (_) {}
  }

  /// Opens Android App Info / Battery settings for HyperOS 3.1 "No restrictions" + "Allow restricted settings".
  Future<void> openAppDetailsSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('openAppDetailsSettings');
    } catch (_) {}
  }
}
