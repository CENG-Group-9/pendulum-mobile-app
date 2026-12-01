import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app/pendulum_session.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Portrait and both landscape sides (no upside-down); tilt reads its axis from the orientation.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  runApp(const PendulumApp());
}

class PendulumApp extends StatefulWidget {
  const PendulumApp({super.key, this.sessionFactory});

  /// Lets tests supply a session with fake links.
  final PendulumSession Function()? sessionFactory;

  @override
  State<PendulumApp> createState() => _PendulumAppState();
}

class _PendulumAppState extends State<PendulumApp> {
  late final PendulumSession _session;

  @override
  void initState() {
    super.initState();
    _session = widget.sessionFactory?.call() ?? PendulumSession();
    _session.start();
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Inverted Pendulum',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: HomePage(session: _session),
    );
  }
}
