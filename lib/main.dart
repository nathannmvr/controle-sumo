import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'data/app_settings.dart';
import 'data/session_store.dart';
import 'data/simulated_robot.dart';
import 'data/sumo_ble_service.dart';
import 'state/config_controller.dart';
import 'state/manual_drive_controller.dart';
import 'state/robot_controller.dart';
import 'state/session_recorder.dart';
import 'ui/app_scope.dart';
import 'ui/screens/scan_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterBluePlus.setLogLevel(LogLevel.warning, color: false);

  final settings = AppSettings();
  await settings.load();

  final ble = SumoBleService();
  final robot = RobotController(ble, SimulatedRobot());
  final config = ConfigController(robot);
  final manual = ManualDriveController(robot);
  final store = SessionStore();
  final recorder = SessionRecorder(
    robot: robot,
    config: config,
    store: store,
    settings: settings,
  );

  runApp(AppScope(
    robot: robot,
    config: config,
    manual: manual,
    recorder: recorder,
    settings: settings,
    store: store,
    child: const SumoControlApp(),
  ));
}

class SumoControlApp extends StatelessWidget {
  const SumoControlApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Vulkaris · Controle Sumô',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: const ScanScreen(),
    );
  }
}
