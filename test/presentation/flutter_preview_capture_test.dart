import 'dart:io';
import 'dart:ui' as ui;

import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/main.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _captureOutDir = String.fromEnvironment('PREVIEW_OUT_DIR');

Future<void> _loadRealFonts() async {
  const fontDir = '/opt/flutter/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final name in [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
    'Roboto-Black.ttf',
    'Roboto-Italic.ttf',
  ]) {
    final f = File('$fontDir/$name');
    if (f.existsSync()) {
      final bytes = await f.readAsBytes();
      roboto.addFont(Future.value(ByteData.sublistView(bytes)));
    }
  }
  await roboto.load();

  final iconsFile = File('$fontDir/MaterialIcons-Regular.otf');
  if (iconsFile.existsSync()) {
    final icons = FontLoader('MaterialIcons');
    final bytes = await iconsFile.readAsBytes();
    icons.addFont(Future.value(ByteData.sublistView(bytes)));
    await icons.load();
  }
}

Future<void> _savePng(WidgetTester tester, GlobalKey boundaryKey, String fileName) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2.0);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return bd!.buffer.asUint8List();
  });
  await tester.runAsync(() async {
    final out = File('$_captureOutDir/$fileName');
    await out.parent.create(recursive: true);
    await out.writeAsBytes(bytes!);
  });
}

void main() {
  sqfliteFfiInit();
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
  );

  testWidgets('Render real Flutter v3.0.0 visual previews for Play Store QA',
      (tester) async {
    if (_captureOutDir.isEmpty) {
      // Skipped during standard CI unless PREVIEW_OUT_DIR dart-define is set.
      return;
    }

    await tester.runAsync(_loadRealFonts);

    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    });

    late NaivesStore store;
    await tester.runAsync(() async {
      final repo = NaivesRepository(
        dbPathOverride: inMemoryDatabasePath,
        databaseFactoryOverride: databaseFactoryFfi,
        clock: fixedClock,
      );
      store = NaivesStore(
        repository: repo,
        notifications: NaivesNotificationService(
          clock: fixedClock,
          enabledForPlatform: false,
        ),
        clock: fixedClock,
      );
      await store.init(includeDemoData: true, startWithSplash: true);
    });

    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: NaivesAccountantApp(
          storeOverride: store,
          startWithSplash: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Allow async image decodes (WebP mascot & Washi grain tile) to settle cleanly.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pumpAndSettle();

    // 1. Animated 3D Splash Screen
    expect(tester.takeException(), isNull);
    await _savePng(tester, boundaryKey, 'preview_01_splash.png');

    // 2. Overview — Sumi Dark
    await tester.tap(find.text('Open My Books'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _savePng(tester, boundaryKey, 'preview_02_overview_sumi.png');

    // 3. Overview — Washi Light
    await tester.runAsync(() => store.toggleTheme());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _savePng(tester, boundaryKey, 'preview_03_overview_washi.png');

    // Switch back to Sumi Dark for remaining screens
    await tester.runAsync(() => store.toggleTheme());
    await tester.pumpAndSettle();

    // 4. Cash & Cards
    await tester.tap(find.text('Cash'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _savePng(tester, boundaryKey, 'preview_04_cash_cards.png');

    // 5. Portfolio (Market vs FX P&L)
    await tester.tap(find.text('Portfolio'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _savePng(tester, boundaryKey, 'preview_05_portfolio.png');

    // 6. Tools — Monthly Close Scorecard & SPT
    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _savePng(tester, boundaryKey, 'preview_06_tools_close.png');

    // 7. Quick Record Sheet (Calculator 000 Numpad)
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3'));
    await tester.tap(find.text('5'));
    await tester.tap(find.text('000'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _savePng(tester, boundaryKey, 'preview_07_quick_record.png');

    await tester.runAsync(() async {
      await store.repository.close();
      store.dispose();
    });
  });
}
