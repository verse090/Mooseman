import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'ui/common.dart';
import 'ui/maker_state.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final app = AppState();
  final maker = MakerState(app);
  await app.load();
  await maker.init();
  runApp(Scope(app: app, maker: maker, child: const MoosemanApp()));
}

class MoosemanApp extends StatelessWidget {
  const MoosemanApp({super.key});

  ThemeData _theme(Brightness b) => ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF378ADD), brightness: b),
        visualDensity: VisualDensity.adaptivePlatformDensity,
      );

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Mooseman',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: const Home(),
      );
}
