import 'package:controle_sumo/core/ble_constants.dart';
import 'package:controle_sumo/core/config_keys.dart';
import 'package:controle_sumo/core/protocol.dart';
import 'package:controle_sumo/core/session_models.dart';
import 'package:controle_sumo/core/session_report.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RobotStatusModel', () {
    test('interpreta pacote autônomo', () {
      final s = RobotStatusModel.fromRawString('SEARCH,S1,L0000,A');
      expect(s.state, RobotState.searching);
      expect(s.strategy, RobotStrategy.circular);
      expect(s.mode, OperationMode.automatic);
      expect(s.anyBorder, isFalse);
    });

    test('interpreta modo manual e flags de borda', () {
      final s = RobotStatusModel.fromRawString('MANUAL,S2,L1001,M\n');
      expect(s.state, RobotState.manual);
      expect(s.strategy, RobotStrategy.zigZag);
      expect(s.mode, OperationMode.manual);
      expect(s.borders, [true, false, false, true]);
      expect(s.borderBits, '1001');
    });

    test('rejeita pacotes inválidos', () {
      for (final raw in [
        'SEARCH,S1,L0000',
        'RUN,S1,L0000,A',
        'STOP,S4,L0000,A',
        'STOP,S1,L00,A',
        'STOP,S1,L0000,X',
      ]) {
        expect(() => RobotStatusModel.fromRawString(raw), throwsFormatException, reason: raw);
      }
    });
  });

  group('RobotSensorModel', () {
    test('999 vira null', () {
      final s = RobotSensorModel.fromRawString('045,032,999,0100');
      expect(s.distances, [45, 32, null]);
      expect(s.borders, [false, true, false, false]);
      expect(s.hasTargetWithin(40), isTrue);
      expect(s.hasTargetWithin(30), isFalse);
    });

    test('rejeita distância fora da faixa', () {
      expect(() => RobotSensorModel.fromRawString('010,032,999,0000'), throwsFormatException);
      expect(() => RobotSensorModel.fromRawString('45,032,999,0000'), throwsFormatException);
      expect(() => RobotSensorModel.fromRawString('045,032,999,0002'), throwsFormatException);
    });
  });

  group('RobotResponse', () {
    test('config e OK,CFG', () {
      final r = RobotResponse.parse('CFG,SHK,10650.08');
      expect(r.kind, ResponseKind.config);
      expect(r.configKey, 'SHK');
      expect(r.configValue, '10650.08');

      final ok = RobotResponse.parse('OK,CFG,SEARCH,30');
      expect(ok.kind, ResponseKind.ok);
      expect(ok.configKey, 'SEARCH');
      expect(ok.configValue, '30');

      final manualSet = RobotResponse.parse('OK,CFG,MANUAL,100');
      expect(manualSet.configKey, 'MANUAL');
      expect(manualSet.configValue, '100');

      final manualGet = RobotResponse.parse('CFG,MANUAL,100');
      expect(manualGet.configKey, 'MANUAL');
      expect(manualGet.configValue, '100');

      final leftMotorSet = RobotResponse.parse('OK,CFG,INVESQ,1');
      expect(leftMotorSet.configKey, 'INVESQ');
      expect(leftMotorSet.configValue, '1');

      final rightMotorGet = RobotResponse.parse('CFG,INVDIR,0');
      expect(rightMotorGet.configKey, 'INVDIR');
      expect(rightMotorGet.configValue, '0');
    });

    test('erro conhecido tem mensagem legível', () {
      final r = RobotResponse.parse('ERR,START,TEST');
      expect(r.errorCode, 'START,TEST');
      expect(r.describe(), contains('TEST'));
    });
  });

  group('responseMatcherFor', () {
    RobotResponse r(String s) => RobotResponse.parse(s);

    test('GETCFG só aceita a própria chave', () {
      final m = responseMatcherFor('GETCFG,SEARCH');
      expect(m(r('CFG,SEARCH,26')), isTrue);
      expect(m(r('CFG,ALIGN,29')), isFalse);
      expect(m(r('OK,STOP,STOP')), isFalse);
      expect(m(r('ERR,CFG,KEY')), isTrue);
      expect(
          responseMatcherFor('GETCFG,INVESQ')(r('CFG,INVESQ,1')), isTrue);
    });

    test('SET, START, STOP, estratégia e modo', () {
      expect(responseMatcherFor('SET,RMIN,200')(r('OK,CFG,RMIN,200')), isTrue);
      expect(responseMatcherFor('SET,RMIN,200')(r('OK,CFG,RMAX,600')), isFalse);
      expect(
          responseMatcherFor('SET,INVDIR,0')(r('OK,CFG,INVDIR,0')), isTrue);
      expect(responseMatcherFor('START')(r('OK,START,COUNT')), isTrue);
      expect(responseMatcherFor('START')(r('OK,START,SEARCH')), isTrue);
      expect(responseMatcherFor('START')(r('OK,START,MANUAL')), isTrue);
      expect(responseMatcherFor('START')(r('ERR,START,EDGE')), isTrue);
      expect(responseMatcherFor('STOP')(r('OK,STOP,STOP')), isTrue);
      expect(responseMatcherFor('S3')(r('OK,STRAT,S3')), isTrue);
      expect(responseMatcherFor('MODE,MANUAL')(r('ERR,MODE,STATE')), isTrue);
      expect(responseMatcherFor('STATUS')(r('OK,STATUS')), isTrue);
      expect(responseMatcherFor('RESETCFG')(r('OK,RESETCFG')), isTrue);
      expect(responseMatcherFor('STATUS')(r('ERR,CMD,UNKNOWN')), isTrue);
    });
  });

  group('mixDrive', () {
    test('E = T + G, D = T − G com saturação', () {
      expect(mixDrive(50, 0), (50, 50));
      expect(mixDrive(50, 20), (70, 30));
      expect(mixDrive(80, 50), (100, 30));
      expect(mixDrive(-100, -100), (-100, 0));
      expect(driveCommand(-100, 100), 'DRIVE,-100,100');
      expect(driveCommand(120, -130), 'DRIVE,100,-100');
    });
  });

  group('ConfigKeySpec', () {
    test('valida limites publicados', () {
      final manual = configSpecFor('MANUAL')!;
      expect(manual.min, 10);
      expect(manual.max, 100);
      expect(manual.defaultValue, '100');
      expect(manual.validate('10'), isNull);
      expect(manual.validate('35'), isNull);
      expect(manual.validate('100'), isNull);
      expect(manual.validate('9'), isNotNull);
      expect(manual.validate('5'), isNotNull);
      expect(manual.validate('101'), isNotNull);
      expect(manual.validate('3.5'), isNotNull);

      final invEsq = configSpecFor('INVESQ')!;
      final invDir = configSpecFor('INVDIR')!;
      expect(invEsq.defaultValue, '0');
      expect(invDir.defaultValue, '1');
      expect(invEsq.min, 0);
      expect(invEsq.max, 1);
      expect(invDir.min, 0);
      expect(invDir.max, 1);
      expect(invEsq.validate('0'), isNull);
      expect(invEsq.validate('1'), isNull);
      expect(invDir.validate('1'), isNull);
      expect(invDir.validate('0'), isNull);
      expect(invEsq.validate('2'), isNotNull);
      expect(invDir.validate('-1'), isNotNull);

      final shp = configSpecFor('SHP')!;
      expect(shp.validate('-0,935'), isNull);
      expect(shp.normalize('-0,935'), '-0.935');
      expect(shp.validate('0'), isNotNull);
      expect(shp.validate('NaN'), isNotNull);

      expect(configKeys.length, 19);
    });
  });

  group('SessionMetrics', () {
    test('detecção e resposta à borda', () {
      final t0 = DateTime(2026, 1, 1, 12);
      SampleRow row(int ms, String state, {int? d, String edges = '0000'}) => SampleRow(
            receivedAt: t0.add(Duration(milliseconds: ms)),
            source: 'sensor',
            state: state,
            mode: 'A',
            strategy: 'S1',
            distanceCenter: d,
            edges: edges,
            rssi: -60,
          );
      final samples = [
        row(0, 'SEARCH'),
        row(500, 'ATTACK', d: 40),
        row(1000, 'EDGE', edges: '1000'),
        row(1200, 'SEARCH'),
        row(1500, 'STOP'),
      ];
      final m = SessionMetrics.compute(
        samples: samples,
        events: const [],
        startedAt: t0,
        endedAt: t0.add(const Duration(milliseconds: 1500)),
        rangeCm: 95,
      );
      expect(m.autonomousTime, const Duration(milliseconds: 1500));
      expect(m.detectionTime, const Duration(milliseconds: 500));
      expect(m.edgeResponses, [const Duration(milliseconds: 200)]);
      expect(m.sharpValidCounts, [0, 1, 0]);
      expect(m.rssiAvg, -60);

      final csv = samplesToCsv(samples);
      expect(csv.split('\n').first, sampleCsvHeader.join(','));
      expect(csv, contains(',AUTO,S1,,40,,'));
    });
  });
}
