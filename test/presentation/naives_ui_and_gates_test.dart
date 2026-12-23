import 'dart:io';

import 'package:flutter/services.dart';

import 'package:fin_os/data/naives_household_sync_adapter.dart';
import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/sync_rules.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/main.dart';
import 'package:fin_os/presentation/mascot/naives_mascot.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
  );

  Future<NaivesStore> buildTestStore({bool startWithSplash = false}) async {
    final repo = NaivesRepository.inMemory(clock: fixedClock);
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
    test('Gate 5 Asset Budget: Vian & Marshella runtime assets stay within budget', () {
      final dir = Directory('assets/mascot');
      expect(dir.existsSync(), isTrue);
      var vianBytes = 0;
      var marshellaWebpBytes = 0;
      var marshellaRuntimeBytes = 0;
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is! File) continue;
        final path = entity.path.replaceAll('\\', '/');
        final len = entity.lengthSync();
        if (path.startsWith('assets/mascot/marshella/')) {
          if (path.endsWith('.webp')) {
            marshellaWebpBytes += len;
            marshellaRuntimeBytes += len;
          } else if (path.endsWith('.svg')) {
            marshellaRuntimeBytes += len;
          }
        } else {
          vianBytes += len;
        }
      }
      expect(vianBytes, greaterThan(0));
      expect(
        vianBytes,
        lessThan(250 * 1024),
        reason: 'Vian assets/mascot/ must be < 250 KB, got $vianBytes bytes',
      );
      expect(marshellaWebpBytes, greaterThan(0));
      expect(
        marshellaWebpBytes,
        lessThan(180 * 1024),
        reason: 'Marshella WebP runtime payload must be < 180 KB, got $marshellaWebpBytes bytes',
      );
      expect(
        marshellaRuntimeBytes,
        lessThan(250 * 1024),
        reason: 'Marshella WebP+SVG runtime footprint must be < 250 KB, got $marshellaRuntimeBytes bytes',
      );
    });

    test('MascotPersona.fromUserKey & NaivesStore.activeMascotPersona resolve accurately', () async {
      expect(MascotPersona.fromUserKey('vian'), MascotPersona.vian);
      expect(MascotPersona.fromUserKey('vianaldi133@gmail.com'), MascotPersona.vian);
      expect(MascotPersona.fromUserKey(''), MascotPersona.vian);
      expect(MascotPersona.fromUserKey(null), MascotPersona.vian);
      expect(MascotPersona.fromUserKey('marshella'), MascotPersona.marshella);
      expect(MascotPersona.fromUserKey('Shella'), MascotPersona.marshella);
      expect(MascotPersona.fromUserKey('partner'), MascotPersona.marshella);
      expect(
        MascotPersona.fromUserKey('marshelladwi7@gmail.com'),
        MascotPersona.marshella,
      );

      final vianRepo = NaivesRepository.inMemory(clock: fixedClock);
      final vianStore = NaivesStore(
        repository: vianRepo,
        clock: fixedClock,
        identityOverride: HouseholdIdentity.vianAndroid,
      );
      await vianStore.init(includeDemoData: false, startWithSplash: false);
      expect(vianStore.activeMascotPersona, MascotPersona.vian); // household
      vianStore.setLens(HouseholdLens.me);
      expect(vianStore.activeMascotPersona, MascotPersona.vian);
      vianStore.setLens(HouseholdLens.partner);
      expect(vianStore.activeMascotPersona, MascotPersona.marshella);
      vianStore.dispose();
      await vianRepo.close();

      final shellaRepo = NaivesRepository.inMemory(clock: fixedClock);
      final shellaStore = NaivesStore(
        repository: shellaRepo,
        clock: fixedClock,
        identityOverride: HouseholdIdentity.shellaWeb,
      );
      await shellaStore.init(includeDemoData: false, startWithSplash: false);
      expect(shellaStore.activeMascotPersona, MascotPersona.marshella); // household
      shellaStore.setLens(HouseholdLens.me);
      expect(shellaStore.activeMascotPersona, MascotPersona.marshella);
      shellaStore.setLens(HouseholdLens.partner);
      expect(shellaStore.activeMascotPersona, MascotPersona.vian);
      shellaStore.dispose();
      await shellaRepo.close();
    });

    testWidgets(
      'NaivesMascot (all 6 moods + SVG fallback) & NaivesSplashHero render cleanly for BOTH Vian and Marshella with disableAnimations true AND false',
      (tester) async {
        const functionalMoods = [
          MascotMood.overviewCalm,
          MascotMood.cashAlert,
          MascotMood.portfolioGrow,
          MascotMood.importDetective,
          MascotMood.vaultZen,
          MascotMood.quickLog,
        ];

        // Explicitly confirm every WebP sticker, 3D hero, and SVG is bundled cleanly.
        for (final base in ['assets/mascot', 'assets/mascot/marshella']) {
          final heroName = base.endsWith('marshella')
              ? 'marshella_3d_floating.webp'
              : 'naives_3d_floating.webp';
          final heroBytes = await rootBundle.load('$base/$heroName');
          expect(heroBytes.lengthInBytes, greaterThan(0));
          final appIconBytes = await rootBundle.load('$base/mascot_app_icon.svg');
          expect(appIconBytes.lengthInBytes, greaterThan(0));
          for (final mood in functionalMoods) {
            final stickerBytes =
                await rootBundle.load('$base/stickers/${mood.slug}.webp');
            expect(stickerBytes.lengthInBytes, greaterThan(0));
            final svgBytes =
                await rootBundle.load('$base/mascot_${mood.slug}.svg');
            expect(svgBytes.lengthInBytes, greaterThan(0));
          }
        }

        for (final persona in MascotPersona.values) {
          for (final disableAnim in [true, false]) {
            await tester.pumpWidget(
              MediaQuery(
                data: MediaQueryData(disableAnimations: disableAnim),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        NaivesSplashHero(persona: persona, size: 120),
                        NaivesMascot(
                          mood: MascotMood.appIcon,
                          persona: persona,
                          size: 40,
                          preferLineSticker: false,
                        ),
                        for (final mood in functionalMoods) ...[
                          NaivesMascot(
                            mood: mood,
                            persona: persona,
                            size: 56,
                            enableFloat: true,
                            preferLineSticker: true,
                          ),
                          NaivesMascot(
                            mood: mood,
                            persona: persona,
                            size: 56,
                            enableFloat: true,
                            preferLineSticker: false,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 100));
            expect(tester.takeException(), isNull);
            expect(find.byType(NaivesSplashHero), findsOneWidget);
            expect(
              find.byType(NaivesMascot),
              findsNWidgets(1 + functionalMoods.length * 2),
            );
          }
        }
      },
    );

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
