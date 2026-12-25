import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/csv_dedupe_engine.dart';
import '../domain/models.dart';
import '../domain/wib_clock.dart';

typedef OnCapturedAlertCallback = Future<void> Function(
  ParsedNotificationAlert alert,
);

/// Diagnostic status of Android's NotificationListenerService bridge.
class AutoCaptureStatus {
  const AutoCaptureStatus({
    required this.supported,
    required this.declared,
    required this.granted,
    required this.captureEnabled,
    required this.queuedCount,
  });

  const AutoCaptureStatus.unsupported()
      : supported = false,
        declared = false,
        granted = false,
        captureEnabled = false,
        queuedCount = 0;

  final bool supported;
  final bool declared;
  final bool granted;
  final bool captureEnabled;
  final int queuedCount;
}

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
    unawaited(_syncNativeCaptureEnabled(enabled));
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

  Future<void> _syncNativeCaptureEnabled(bool enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>(
        'setCaptureEnabled',
        {'enabled': enabled},
      );
    } catch (_) {
      // Safe no-op in widget tests or older native shells.
    }
  }

  /// Queries live manifest declaration, Android permission grant, toggle state, and queued alert count.
  Future<AutoCaptureStatus> getStatus() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const AutoCaptureStatus.unsupported();
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getListenerStatus',
      );
      if (raw == null) {
        final granted = await isListenerPermissionGranted();
        return AutoCaptureStatus(
          supported: true,
          declared: granted,
          granted: granted,
          captureEnabled: false,
          queuedCount: 0,
        );
      }
      return AutoCaptureStatus(
        supported: true,
        declared: raw['declared'] == true,
        granted: raw['granted'] == true,
        captureEnabled: raw['captureEnabled'] == true,
        queuedCount: (raw['queuedCount'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return const AutoCaptureStatus(
        supported: true,
        declared: false,
        granted: false,
        captureEnabled: false,
        queuedCount: 0,
      );
    }
  }

  /// Drains alerts captured natively while Flutter was backgrounded or killed.
  Future<int> drainQueuedAlerts({
    required List<CategoryItem> Function() getCategories,
    required OnCapturedAlertCallback onAlert,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return 0;
    try {
      final rawList = await _channel.invokeListMethod<dynamic>(
        'drainQueuedAlerts',
      );
      if (rawList == null || rawList.isEmpty) return 0;
      var ingested = 0;
      for (final item in rawList) {
        if (item is! Map) continue;
        final args = Map<String, dynamic>.from(item);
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
          ingested++;
        }
      }
      return ingested;
    } catch (_) {
      return 0;
    }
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
