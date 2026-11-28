import 'dart:io';
import 'dart:math' as math;

import 'package:controle_sumo/data/app_settings.dart';
import 'package:controle_sumo/data/session_store.dart';
import 'package:controle_sumo/data/simulated_robot.dart';
import 'package:controle_sumo/data/sumo_ble_service.dart';
import 'package:controle_sumo/state/config_controller.dart';
import 'package:controle_sumo/state/manual_drive_controller.dart';
import 'package:controle_sumo/state/robot_controller.dart';
import 'package:controle_sumo/state/session_recorder.dart';
import 'package:controle_sumo/ui/app_scope.dart';
import 'package:controle_sumo/ui/screens/manual_screen.dart';
import 'package:controle_sumo/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Fontes reais (fora do teste: o carregamento agenda um frame de "fontes mudaram").
  setUpAll(() async {
    await _loadFont('Inter', ['assets/fonts/Inter-700.ttf', 'assets/fonts/Inter-900.ttf']);
    await _loadFont('Orbitron', ['assets/fonts/Orbitron-900.ttf']);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  testWidgets('controle manual na horizontal cabe na tela sem overflow', (tester) async {

    for (final size in const [Size(915, 412), Size(780, 360), Size(1280, 600)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;

      final robot = RobotController(SumoBleService(), SimulatedRobot(random: math.Random(1)));
      final config = ConfigController(robot);
      final manual = ManualDriveController(robot);
      final settings = AppSettings();
      final store = SessionStore();
      final recorder = SessionRecorder(
          robot: robot, config: config, store: store, settings: settings);

      await tester.pumpWidget(AppScope(
        robot: robot,
        config: config,
        manual: manual,
        recorder: recorder,
        settings: settings,
        store: store,
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: const ManualDriveScreen(),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'overflow em $size');
      expect(find.text('FRENTE'), findsOneWidget);
      expect(find.text('TRÁS'), findsOneWidget);
      expect(find.text('ESQ.'), findsOneWidget);
      expect(find.text('DIR.'), findsOneWidget);
      expect(find.text('PARAR'), findsOneWidget);

      if (size == const Size(915, 412) && Platform.environment['SAVE_LAYOUT_PNG'] != null) {
        await expectLater(find.byType(ManualDriveScreen),
            matchesGoldenFile('goldens/manual_landscape.png'));
      }

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
      manual.dispose();
      recorder.dispose();
      config.dispose();
      robot.dispose();
    }
    tester.view.reset();
  });
}
