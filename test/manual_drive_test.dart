import 'dart:math' as math;

import 'package:controle_sumo/core/ble_constants.dart';
import 'package:controle_sumo/data/simulated_robot.dart';
import 'package:controle_sumo/data/sumo_ble_service.dart';
import 'package:controle_sumo/state/manual_drive_controller.dart';
import 'package:controle_sumo/state/robot_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// Controle manual por setas contra o robô simulado.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RobotController robot;
  late ManualDriveController manual;

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  setUp(() async {
    robot = RobotController(SumoBleService(), SimulatedRobot(random: math.Random(3)));
    manual = ManualDriveController(robot);
    expect(await robot.connectDemo(), isTrue);
    expect((await robot.setConfig('TEST', '0')).success, isTrue);
    expect((await robot.setMode(OperationMode.manual)).statusConfirmed, isTrue);
  });

  tearDown(() async {
    manual.dispose();
    await robot.disconnect();
    robot.dispose();
  });

  test('com a tela aberta o robô permanece em MANUAL após a contagem', () async {
    manual.attach();
    expect((await robot.start()).success, isTrue);
    await wait(3300);
    expect(robot.status?.state, RobotState.manual);
    expect(manual.sending, isTrue);

    // Sem tocar nas setas por 1,5 s: o envio de DRIVE,0,0 mantém MANUAL.
    await wait(1500);
    expect(robot.status?.state, RobotState.manual);
    expect(robot.status?.mode, OperationMode.manual);
    expect(robot.lastDrive, (0, 0));
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('setas viram DRIVE: frente, giro e soltar', () async {
    manual.attach();
    await robot.start();
    await wait(3300);
    expect(manual.canDrive, isTrue);

    manual.setArrow(DriveArrow.forward, true);
    await wait(150);
    expect(robot.lastDrive, (100, 100));

    manual.setArrow(DriveArrow.right, true);
    await wait(150);
    expect(robot.lastDrive, (100, 0));

    manual.setArrow(DriveArrow.forward, false);
    await wait(150);
    expect(robot.lastDrive, (100, -100)); // gira no lugar para a direita

    manual.setArrow(DriveArrow.right, false);
    manual.setArrow(DriveArrow.backward, true);
    manual.setArrow(DriveArrow.left, true);
    await wait(150);
    expect(robot.lastDrive, (-100, 0));

    manual.releaseAll();
    await wait(150);
    expect(robot.lastDrive, (0, 0));
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('sair da tela para os envios e o firmware volta a STOP', () async {
    manual.attach();
    await robot.start();
    await wait(3300);
    expect(robot.status?.state, RobotState.manual);

    manual.detach();
    expect(manual.sending, isFalse);
    await wait(BleConstants.firmwareDeadman.inMilliseconds + 400);
    expect(robot.status?.state, RobotState.stopped);
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('PARAR solta as setas e encerra o manual', () async {
    manual.attach();
    await robot.start();
    await wait(3300);
    manual.setArrow(DriveArrow.forward, true);
    final o = await robot.stop();
    expect(o.statusConfirmed, isTrue);
    expect(manual.isPressed(DriveArrow.forward), isFalse);
    expect(manual.sending, isFalse);
  }, timeout: const Timeout(Duration(seconds: 20)));
}
