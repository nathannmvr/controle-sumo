import 'dart:math' as math;

import 'package:controle_sumo/core/ble_constants.dart';
import 'package:controle_sumo/core/config_keys.dart';
import 'package:controle_sumo/data/simulated_robot.dart';
import 'package:controle_sumo/data/sumo_ble_service.dart';
import 'package:controle_sumo/state/config_controller.dart';
import 'package:controle_sumo/state/robot_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// Testes do modo demonstração usando o RobotController de verdade
/// (fila de comandos, correlação de respostas e confirmação por Status).
void main() {
  late RobotController robot;

  setUp(() async {
    robot = RobotController(SumoBleService(), SimulatedRobot(random: math.Random(1)));
    expect(await robot.connectDemo(), isTrue);
    expect(robot.isDemo, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });

  tearDown(() async {
    await robot.disconnect();
    robot.dispose();
  });

  test('conecta parado e recusa START com TEST=1', () async {
    expect(robot.isReady, isTrue);
    expect(robot.status?.state, RobotState.stopped);
    final o = await robot.start();
    expect(o.success, isFalse);
    expect(o.response?.errorCode, 'START,TEST');
  });

  test('config: leitura, gravação e validação cruzada', () async {
    final read = await robot.getConfig('RANGE');
    expect(read.response?.configValue, '95.0');

    final ok = await robot.setConfig('SEARCH', '30');
    expect(ok.success, isTrue);
    expect(ok.response?.raw, 'OK,CFG,SEARCH,30');

    final bad = await robot.setConfig('RMIN', '900');
    expect(bad.success, isFalse);
    expect(bad.response?.errorCode, 'CFG,RANGE');

    final unknown = await robot.getConfig('XYZ');
    expect(unknown.response?.errorCode, 'CFG,KEY');
  });

  test('MANUAL=100 é salvo e exibido após confirmação do robô', () async {
    final config = ConfigController(robot);
    try {
      await config.loadAll();
      final manual = configSpecFor('MANUAL')!;
      expect(config.value('MANUAL'), '100');

      final saved = await config.save(manual, '100');
      expect(saved.success, isTrue);
      expect(saved.command, 'SET,MANUAL,100');
      expect(saved.response?.raw, 'OK,CFG,MANUAL,100');
      expect(config.value('MANUAL'), '100');

      final read = await robot.getConfig('MANUAL');
      expect(read.response?.raw, 'CFG,MANUAL,100');

      final aboveLimit = await config.save(manual, '101');
      expect(aboveLimit.success, isFalse);
    } finally {
      config.dispose();
    }
  });

  test('inversões independentes só são editáveis em STOP', () async {
    final config = ConfigController(robot);
    try {
      await config.loadAll();
      final left = configSpecFor('INVESQ')!;
      final right = configSpecFor('INVDIR')!;
      expect(config.value('INVESQ'), '0');
      expect(config.value('INVDIR'), '1');
      expect(config.canEdit, isTrue);

      final leftSaved = await config.save(left, '1');
      expect(leftSaved.success, isTrue);
      expect(leftSaved.command, 'SET,INVESQ,1');
      expect(leftSaved.response?.raw, 'OK,CFG,INVESQ,1');
      expect(config.value('INVESQ'), '1');
      expect(config.value('INVDIR'), '1');

      final rightSaved = await config.save(right, '0');
      expect(rightSaved.success, isTrue);
      expect(rightSaved.command, 'SET,INVDIR,0');
      expect(rightSaved.response?.raw, 'OK,CFG,INVDIR,0');
      expect(config.value('INVESQ'), '1');
      expect(config.value('INVDIR'), '0');

      expect((await robot.getConfig('INVESQ')).response?.raw, 'CFG,INVESQ,1');
      expect((await robot.getConfig('INVDIR')).response?.raw, 'CFG,INVDIR,0');

      await robot.setConfig('TEST', '0');
      final start = await robot.start();
      expect(start.response?.raw, 'OK,START,SEARCH');
      expect(robot.status?.state.isAutonomousMotion, isTrue);
      expect(config.canEdit, isFalse);
      expect((await config.save(left, '0')).success, isFalse);

      await robot.stop();
      expect(config.canEdit, isTrue);
    } finally {
      config.dispose();
    }
  });

  test('manual: START imediato, DRIVE e dead-man de 350 ms', () async {
    expect((await robot.setConfig('TEST', '0')).success, isTrue);
    final mode = await robot.setMode(OperationMode.manual);
    expect(mode.statusConfirmed, isTrue);

    final start = await robot.start();
    expect(start.success, isTrue);
    expect(start.response?.raw, 'OK,START,MANUAL');
    expect(robot.status?.state, RobotState.manual);

    // Envia DRIVE a cada 100 ms por 1 s: continua em MANUAL.
    for (var i = 0; i < 10; i++) {
      robot.sendDrive(20, 20);
      await Future<void>.delayed(BleConstants.driveInterval);
    }
    expect(robot.status?.state, isIn([RobotState.manual, RobotState.fault]));

    // Para de enviar: o simulador volta a STOP.
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(robot.status?.state, isIn([RobotState.stopped, RobotState.fault]));
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('autônomo: START, busca e STOP confirmado', () async {
    await robot.setConfig('TEST', '0');
    expect((await robot.setStrategy(RobotStrategy.aggressive)).statusConfirmed, isTrue);
    expect(robot.status?.strategy, RobotStrategy.aggressive);

    final start = await robot.start();
    expect(start.response?.raw, 'OK,START,SEARCH');
    expect(robot.status?.state.isAutonomousMotion, isTrue);
    expect(robot.status?.mode, OperationMode.automatic);

    final stop = await robot.stop();
    expect(stop.success, isTrue);
    expect(stop.statusConfirmed, isTrue);
    expect(robot.status?.state, RobotState.stopped);
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('queda de link simulada desconecta', () async {
    robot.simulateLinkLoss();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(robot.phase, LinkPhase.disconnected);
    expect(robot.canReconnect, isTrue);
    expect(await robot.reconnect(), isTrue);
    expect(robot.isReady, isTrue);
  });

  test('sensores chegam no formato do firmware', () async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final s = robot.sensors;
    expect(s, isNotNull);
    for (final d in s!.distances) {
      if (d != null) expect(d, inInclusiveRange(20, 150));
    }
    expect(robot.status?.borders.length, 4);
  });
}
