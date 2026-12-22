import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'core/repository/finance_repository.dart';
import 'core/state/fin_os_store.dart';
import 'core/theme/fin_theme.dart';
import 'features/shell/fin_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = kIsWeb
      ? InMemoryFinanceRepository()
      : SqliteFinanceRepository();
  final store = FinOsStore(repository: repo);
  await store.init();
  runApp(FinOsApp(store: store));
}

class FinOsApp extends StatelessWidget {
  const FinOsApp({super.key, required this.store});

  final FinOsStore store;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        return MaterialApp(
          title: 'FinOS',
          debugShowCheckedModeBanner: false,
          theme: FinTheme.light(),
          darkTheme: FinTheme.dark(),
          themeMode:
              store.config.darkMode ? ThemeMode.dark : ThemeMode.light,
          home: FinShell(store: store),
        );
      },
    );
  }
}
