import 'dart:io';
import 'dart:math' as math;

import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/naives_shell.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:fin_os/presentation/widgets/naives_charts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

double _relativeLuminance(Color c) {
  double linear(double ch) => ch <= 0.03928
      ? ch / 12.92
      : math.pow((ch + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
  );

  Future<NaivesStore> buildStore({bool demo = true}) async {
    final repo = NaivesRepository.inMemory(clock: fixedClock);
    final store = NaivesStore(
      repository: repo,
      notifications: NaivesNotificationService(
        clock: fixedClock,
        enabledForPlatform: false,
      ),
      clock: fixedClock,
    );
    await store.init(includeDemoData: demo, startWithSplash: false);
    return store;
  }

  Widget wrapShell(
    NaivesStore store, {
    Size size = const Size(390, 844),
    double textScale = 1.0,
    bool dark = true,
    bool disableAnimations = true,
  }) {
    return MaterialApp(
      theme: NaivesTheme.build(
        dark ? NaivesColors.sumiDark : NaivesColors.washiLight,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: NaivesShell(store: store),
      ),
    );
  }

  group('v6.1.0 Waves 3+4 — WCAG AA & Static Craft Gates', () {
    test('ink, ink2, and ink3 achieve >= 4.5:1 WCAG AA on canvas, surface & elevated', () {
      for (final entry in {
        'sumiDark': NaivesColors.sumiDark,
        'washiLight': NaivesColors.washiLight,
      }.entries) {
        final palette = entry.value;
        final bgs = {
          'canvas': palette.canvas,
          'surface': palette.surface,
          'elevated': palette.elevated,
        };
        final fgs = {
          'ink': palette.ink,
          'ink2': palette.ink2,
          'ink3': palette.ink3,
        };
        for (final fg in fgs.entries) {
          for (final bg in bgs.entries) {
            final ratio = _contrastRatio(fg.value, bg.value);
            expect(
              ratio,
              greaterThanOrEqualTo(4.5),
              reason:
                  '${entry.key} ${fg.key} on ${bg.key} contrast was ${ratio.toStringAsFixed(2)}:1',
            );
          }
        }
      }
    });

    test('lib/presentation contains zero raw AlertDialog or DropdownButtonHideUnderline', () {
      final presDir = Directory('lib/presentation');
      expect(presDir.existsSync(), isTrue);
      final offenders = <String>[];
      for (final entity in presDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final content = entity.readAsStringSync();
        if (content.contains('AlertDialog(')) {
          offenders.add('${entity.path}: AlertDialog(');
        }
        if (content.contains('DropdownButtonHideUnderline(')) {
          offenders.add('${entity.path}: DropdownButtonHideUnderline(');
        }
      }
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    });
  });

  group('v6.1.0 Waves 3+4 — Kakeibo Modals, Vault & Micro-Delight', () {
    testWidgets(
      'Overview Budget Cap and Tools SPT Tax Year use cohesive Kakeibo modal sheets',
      (tester) async {
        final store = await buildStore();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await store.repository.close();
          store.dispose();
        });

        await tester.pumpWidget(wrapShell(store));
        await tester.pumpAndSettle();

        // Open Budget Cap sheet from Overview.
        final capPill = find.text('Cap ✎');
        await tester.scrollUntilVisible(
          capPill,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(capPill);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('kakeibo_modal_sheet')), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Core Monthly Budget Cap'), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, '12000000');
        await tester.tap(find.text('Save Cap'));
        await tester.pumpAndSettle();
        expect(store.settings.coreMonthlyBudgetIdr, 12000000);

        // Open Coretax SPT Tax Year option sheet in Tools -> Close.
        await tester.tap(find.text('Tools'));
        await tester.pumpAndSettle();
        final yearPill = find.byKey(const ValueKey('spt_tax_year_pill'));
        await tester.scrollUntilVisible(
          yearPill,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(yearPill);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('kakeibo_modal_sheet')), findsOneWidget);
        expect(find.text('Coretax SPT Tax Year'), findsOneWidget);
        await tester.tap(find.text('Tax Year 2025').last);
        await tester.pumpAndSettle();
        expect(find.text('Tax Year 2025'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Vault reorganizes cleanly with plain-language Auto-Capture and collapsible Danger Zone',
      (tester) async {
        final store = await buildStore();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await store.repository.close();
          store.dispose();
        });

        await tester.pumpWidget(wrapShell(store));
        await tester.pumpAndSettle();
        store.setTab(3);
        store.setToolsSub(2);
        await tester.pumpAndSettle();

        expect(find.text('HOUSEHOLD & SYNC'), findsOneWidget);
        expect(find.text('Bank Auto-Capture & Alerts'), findsOneWidget);
        expect(
          find.text('Optional Automation (Feature-Flagged)'),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('vault_danger_zone_content')),
          findsNothing,
        );

        final toggle = find.byKey(const ValueKey('vault_danger_zone_toggle'));
        await tester.scrollUntilVisible(
          toggle,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('vault_danger_zone_content')),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Load Demo Data'));
        await tester.tap(find.text('Load Demo Data'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('kakeibo_modal_sheet')), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Load Dummy Demo Data?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CashflowSixMonthBars highlights selected column and jumps only on non-current months',
      (tester) async {
        String? jumped;
        final months = const [
          CashflowMonthBarData(
            label: 'Jul',
            incomeIdr: 10000000,
            expenseIdr: 5000000,
            investedIdr: 2000000,
            periodYm: '2026-07',
          ),
          CashflowMonthBarData(
            label: 'Aug',
            incomeIdr: 10000000,
            expenseIdr: 6000000,
            investedIdr: 2000000,
            periodYm: '2026-08',
          ),
          CashflowMonthBarData(
            label: 'Sep',
            incomeIdr: 10000000,
            expenseIdr: 4000000,
            investedIdr: 3000000,
            periodYm: '2026-09',
          ),
          CashflowMonthBarData(
            label: 'Oct',
            incomeIdr: 11000000,
            expenseIdr: 5000000,
            investedIdr: 3000000,
            periodYm: '2026-10',
          ),
          CashflowMonthBarData(
            label: 'Nov',
            incomeIdr: 11000000,
            expenseIdr: 7000000,
            investedIdr: 2000000,
            periodYm: '2026-11',
          ),
          CashflowMonthBarData(
            label: 'Dec',
            incomeIdr: 12000000,
            expenseIdr: 5000000,
            investedIdr: 4000000,
            periodYm: '2026-12',
            isCurrent: true,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: NaivesTheme.build(NaivesColors.sumiDark),
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: CashflowSixMonthBars(
                  months: months,
                  onJumpToMonth: (ym) => jumped = ym,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final paintArea = find.descendant(
          of: find.byType(CashflowSixMonthBars),
          matching: find.byType(GestureDetector),
        );
        final rect = tester.getRect(paintArea.first);

        // Tap column 0 (Jul) -> readout + jump button appear.
        await tester.tapAt(Offset(rect.left + 20, rect.top + 40));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('cashflow_bar_readout')), findsOneWidget);
        expect(find.byKey(const ValueKey('cashflow_bar_jump_btn')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('cashflow_bar_jump_btn')));
        await tester.pump();
        expect(jumped, '2026-07');

        // Tap column 5 (Dec, isCurrent) -> readout shown, NO jump button.
        await tester.tapAt(Offset(rect.right - 20, rect.top + 40));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('cashflow_bar_readout')), findsOneWidget);
        expect(find.byKey(const ValueKey('cashflow_bar_jump_btn')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Close & Lock triggers Hanko stamp transition cleanly with animations enabled and disabled',
      (tester) async {
        for (final reduceMotion in [false, true]) {
          final store = await buildStore();
          await tester.binding.setSurfaceSize(const Size(390, 844));
          store.setTab(3);
          store.setToolsSub(0);

          await tester.pumpWidget(
            wrapShell(store, disableAnimations: reduceMotion),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));

          final lockBtn = find.byKey(const ValueKey('close_lock_month_btn'));
          await tester.scrollUntilVisible(
            lockBtn,
            250,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
          await tester.tap(lockBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));

          expect(store.isPeriodLocked(store.selectedYm), isTrue);
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('close_scorecard_hanko')),
              matching: find.text('済'),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          // Unlock cleanly.
          await tester.tap(lockBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(store.isPeriodLocked(store.selectedYm), isFalse);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          await tester.binding.setSurfaceSize(null);
          await store.repository.close();
          store.dispose();
        }
      },
    );

    for (final cfg in [
      (size: const Size(390, 844), dark: true, label: '390x844 Sumi Dark'),
      (size: const Size(390, 844), dark: false, label: '390x844 Washi Light'),
      (size: const Size(412, 915), dark: true, label: '412x915 Sumi Dark'),
      (size: const Size(412, 915), dark: false, label: '412x915 Washi Light'),
    ]) {
      testWidgets(
        'Responsive QA: Tools Close & Vault (Danger Zone expanded) have 0 overflows (${cfg.label} @ 1.15x)',
        (tester) async {
          final store = await buildStore();
          await tester.binding.setSurfaceSize(cfg.size);
          addTearDown(() async {
            await tester.binding.setSurfaceSize(null);
            await store.repository.close();
            store.dispose();
          });

          await tester.pumpWidget(
            wrapShell(
              store,
              size: cfg.size,
              textScale: 1.15,
              dark: cfg.dark,
            ),
          );
          await tester.pumpAndSettle();

          // Tools -> Close
          store.setTab(3);
          store.setToolsSub(0);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Tools -> Vault (collapsed and expanded Danger Zone)
          store.setToolsSub(2);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final toggle = find.byKey(const ValueKey('vault_danger_zone_toggle'));
          await tester.scrollUntilVisible(
            toggle,
            300,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
