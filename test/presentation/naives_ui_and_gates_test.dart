import 'dart:io';

import 'package:fin_os/data/naives_household_sync_adapter.dart';
import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/main.dart';
import 'package:fin_os/presentation/mascot/naives_mascot.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
  );

  Future<NaivesStore> buildTestStore({bool startWithSplash = false}) async {
    final repo = NaivesRepository(
      dbPathOverride: inMemoryDatabasePath,
      databaseFactoryOverride: databaseFactoryFfi,
      clock: fixedClock,
    );
    final store = NaivesStore(
      repository: repo,
      notifications: NaivesNotificationService(
        clock: fixedClock,
        enabledForPlatform: false,
      ),
      clock: fixedClock,
    );
    await store.init(
      includeDemoData: true,
      startWithSplash: startWithSplash,
    );
    return store;
  }

  group('Gate 4 & Gate 5 — Mascot, Responsive Layouts, CRUD Undo & Asset Budget', () {
    test('Gate 5 Asset Budget: total assets/mascot/ WebP + SVG footprint < 250 KB', () {
      final dir = Directory('assets/mascot');
      expect(dir.existsSync(), isTrue);
      var totalBytes = 0;
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is File) {
          totalBytes += entity.lengthSync();
        }
      }
      expect(totalBytes, greaterThan(0));
      expect(
        totalBytes,
        lessThan(250 * 1024),
        reason: 'assets/mascot/ must be < 250 KB, got $totalBytes bytes',
      );
    });

    testWidgets('NaivesMascot renders cleanly with disableAnimations true AND false',
        (tester) async {
      for (final disableAnim in [true, false]) {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnim),
            child: const Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                children: [
                  NaivesMascot(
                    mood: MascotMood.overviewCalm,
                    size: 56,
                    enableFloat: true,
                    preferLineSticker: true,
                  ),
                  NaivesMascot(
                    mood: MascotMood.cashAlert,
                    size: 56,
                    enableFloat: true,
                    preferLineSticker: false,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        expect(find.byType(NaivesMascot), findsNWidgets(2));
      }
    });

    testWidgets(
        'Responsive 390x844 & 412x915 at textScaleFactor 1.15 in Sumi Dark & Washi Light have 0 overflows',
        (tester) async {
      final sizes = [const Size(390, 844), const Size(412, 915)];

      for (final size in sizes) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = 1.15;
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        });

        late NaivesStore store;
        await tester.runAsync(() async {
          store = await buildTestStore(startWithSplash: false);
        });

        await tester.pumpWidget(
          NaivesAccountantApp(
            storeOverride: store,
            startWithSplash: false,
          ),
        );
        await tester.pumpAndSettle();

        // Check both Sumi Dark and Washi Light across all 4 tabs & sub-tabs!
        for (final themePass in [0, 1]) {
          if (themePass == 1) {
            await tester.runAsync(() async => store.toggleTheme());
            await tester.pumpAndSettle();
          }

          // Overview tab
          expect(find.text('INVESTABLE NET WORTH'), findsOneWidget);
          final ovErr = tester.takeException();
          expect(ovErr, isNull, reason: ovErr?.toString());

          // Cash tab -> Wallets, Cicilan, Ledger
          await tester.tap(find.text('Cash'));
          await tester.pumpAndSettle();
          expect(find.text('Cashflow & Cards'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.tap(find.text('Cicilan'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(find.text('Ledger'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Portfolio tab
          await tester.tap(find.text('Portfolio'));
          await tester.pumpAndSettle();
          expect(find.text('Wealth & Portfolio'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Tools tab -> Close, Import, Vault, Mascot
          await tester.tap(find.text('Tools'));
          await tester.pumpAndSettle();
          expect(find.text('Tools, Close & Identity'), findsOneWidget);
          expect(tester.takeException(), isNull);

          for (final subLbl in ['Import', 'Vault', 'Mascot', 'Close']) {
            await tester.tap(find.text(subLbl));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }

          // Back to Overview
          await tester.tap(find.text('Overview'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await tester.runAsync(() async {
          await store.repository.close();
          store.dispose();
        });
      }
    });

    testWidgets(
        'Quick Record 000 numpad persists to SQLite, Undo reverts cleanly, and Privacy Eye masks amounts',
        (tester) async {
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
        store = await buildTestStore(startWithSplash: true);
      });

      await tester.pumpWidget(
        NaivesAccountantApp(
          storeOverride: store,
          startWithSplash: true,
        ),
      );
      await tester.pumpAndSettle();

      // 1. Splash screen opens -> tap "Open My Books"
      expect(find.text('Open My Books'), findsOneWidget);
      await tester.tap(find.text('Open My Books'));
      await tester.pumpAndSettle();

      // 2. Privacy Eye masks Rp totals
      await tester.tap(find.byTooltip('Toggle Privacy Mask'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rp •••••••'), findsWidgets);

      await tester.tap(find.byTooltip('Toggle Privacy Mask'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pumpAndSettle();

      // 3. Docked Center (+) opens Quick Record calculator numpad
      final beforeCount = store.snapshot.transactions.length;
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Quick Record'), findsOneWidget);

      await tester.enterText(
        find.byType(TextField).first,
        'Kopi Tuku Test',
      );
      await tester.tap(find.text('5'));
      await tester.tap(find.text('0'));
      await tester.tap(find.text('000'));
      await tester.pump();
      expect(find.text('Rp 50.000'), findsOneWidget);

      await tester.tap(find.text('Log'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pumpAndSettle();
      expect(store.snapshot.transactions.length, beforeCount + 1);
      expect(
        store.snapshot.transactions.any(
          (t) => t.merchant == 'Kopi Tuku Test' && t.amountIdr == 50000,
        ),
        isTrue,
      );

      // 4. Tap 5-second Undo snackbar -> reverts SQLite write cleanly!
      expect(find.text('Undo'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pumpAndSettle();
      expect(store.snapshot.transactions.length, beforeCount);

      await tester.runAsync(() async {
        await store.repository.close();
        store.dispose();
      });
    });

    test('Milestone 4: Household sync filters strictly by owner_scope & app works with autoCapture OFF',
        () async {
      final store = await buildTestStore(startWithSplash: false);
      expect(store.settings.autoCaptureEnabled, isFalse);
      expect(store.settings.householdSyncEnabled, isFalse);

      // Turning auto-capture OFF keeps all core operations 100% functional.
      final comp = store.computed;
      expect(comp.investableNetWorthIdr, greaterThan(0));

      // Household sync filter exports ONLY household/family_support transactions (never personal!).
      final filtered = NaivesHouseholdSyncAdapter.filterForHouseholdSync(
        store.snapshot,
      );
      expect(filtered.transactions, isNotEmpty);
      expect(
        filtered.transactions.every(
          (t) =>
              t.ownerScope == OwnerScope.household ||
              t.ownerScope == OwnerScope.familySupport,
        ),
        isTrue,
      );

      await store.updateSettings(
        store.settings.copyWith(householdSyncEnabled: true),
      );
      final syncRes = await store.householdSync.pushEncryptedBundle(
        snapshot: store.snapshot,
        endpointUrl: '',
        sharedPassphrase: 'HouseholdSecret2026!',
      );
      expect(syncRes.success, isTrue);
      expect(syncRes.encryptedPayloadBytes, greaterThan(100));

      await store.repository.close();
      store.dispose();
    });
  });
}
