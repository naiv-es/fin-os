import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'data/naives_repository.dart';
import 'data/sync/supabase_config.dart';
import 'presentation/screens/naives_shell.dart';
import 'presentation/state/naives_store.dart';
import 'presentation/theme/naives_theme.dart';
import 'presentation/theme/web_theme_sync.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseConfig.initializeIfConfigured();
  runApp(const NaivesAccountantApp());
}

/// Naives Accountant v6.1.0 — Production Application Entrypoint.
class NaivesAccountantApp extends StatefulWidget {
  const NaivesAccountantApp({
    super.key,
    this.storeOverride,
    this.startWithSplash = true,
  });

  final NaivesStore? storeOverride;
  final bool startWithSplash;

  @override
  State<NaivesAccountantApp> createState() => _NaivesAccountantAppState();
}

class _NaivesAccountantAppState extends State<NaivesAccountantApp> {
  late NaivesStore _store;
  late bool _ownsStore;
  late final ThemeData _washiTheme;
  late final ThemeData _sumiTheme;
  bool? _lastSyncedWebTheme;

  @override
  void initState() {
    super.initState();
    _washiTheme = NaivesTheme.build(NaivesColors.washiLight);
    _sumiTheme = NaivesTheme.build(NaivesColors.sumiDark);
    if (widget.storeOverride != null) {
      _store = widget.storeOverride!;
      _ownsStore = false;
    } else {
      _store = NaivesStore(repository: NaivesRepository());
      _ownsStore = true;
      _store.init(
        includeDemoData: false,
        startWithSplash: widget.startWithSplash,
      );
    }
  }

  @override
  void didUpdateWidget(covariant NaivesAccountantApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.storeOverride != null &&
        widget.storeOverride != oldWidget.storeOverride) {
      _store = widget.storeOverride!;
      _ownsStore = false;
    }
  }

  @override
  void dispose() {
    if (_ownsStore) {
      _store.repository.close();
      _store.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _store.isSumiDarkNotifier,
      builder: (context, isSumiDark, _) {
        if (kIsWeb && _lastSyncedWebTheme != isSumiDark) {
          _lastSyncedWebTheme = isSumiDark;
          syncWebTheme(isSumiDark);
        }
        return MaterialApp(
          title: 'naives accountant',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const _NaivesScrollBehavior(),
          theme: _washiTheme,
          darkTheme: _sumiTheme,
          themeMode: isSumiDark ? ThemeMode.dark : ThemeMode.light,
          builder: kIsWeb
              ? (context, child) {
                  if (child == null) return const SizedBox.shrink();
                  return LayoutBuilder(
                    builder: (ctx, constraints) {
                      if (constraints.maxWidth <= 500) return child;
                      final frameH = constraints.maxHeight.clamp(680.0, 915.0);
                      return ColoredBox(
                        color: isSumiDark
                            ? const Color(0xFF0A0B0D)
                            : const Color(0xFFE7E2D8),
                        child: Center(
                          child: Container(
                            width: 412,
                            height: frameH,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(
                                color: isSumiDark
                                    ? const Color(0xFF282B31)
                                    : const Color(0xFFD0C9BC),
                                width: 1.5,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x55000000),
                                  blurRadius: 36,
                                  offset: Offset(0, 14),
                                ),
                              ],
                            ),
                            child: child,
                          ),
                        ),
                      );
                    },
                  );
                }
              : null,
          home: NaivesShell(store: _store),
        );
      },
    );
  }
}

class _NaivesScrollBehavior extends MaterialScrollBehavior {
  const _NaivesScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      };
}
