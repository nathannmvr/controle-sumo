/// Identificadores BLE e tempos definidos pelo firmware `SumoNanoESP32.ino`.
class BleConstants {
  BleConstants._();

  static const String deviceName = 'SUMO-NANO-ESP32';
  static const String namePrefix = 'SUMO';

  static const String serviceUuid = 'e7d80001-5401-478d-87a5-fc70d8c5e000';
  static const String charCommandUuid = 'e7d80002-5401-478d-87a5-fc70d8c5e000';
  static const String charStatusUuid = 'e7d80003-5401-478d-87a5-fc70d8c5e000';
  static const String charSensorsUuid = 'e7d80004-5401-478d-87a5-fc70d8c5e000';
  static const String charResponseUuid = 'e7d80005-5401-478d-87a5-fc70d8c5e000';

  /// Período de notificação do Status/Sensores no firmware.
  static const Duration statusPeriod = Duration(milliseconds: 500);

  /// Status considerado desatualizado após este tempo sem notificações.
  static const Duration statusStaleAfter = Duration(milliseconds: 1500);

  /// Intervalo de envio de `DRIVE` enquanto o dead-man está pressionado.
  static const Duration driveInterval = Duration(milliseconds: 100);

  /// Dead-man do firmware: sem `DRIVE` por esse tempo, o robô volta a STOP.
  static const Duration firmwareDeadman = Duration(milliseconds: 350);
}

enum RobotState {
  stopped('STOP', 'PARADO'),
  // Mantido para interpretar status de firmware antigo; novas partidas não usam COUNT.
  counting('COUNT', 'INICIANDO'),
  searching('SEARCH', 'EM BUSCA'),
  attacking('ATTACK', 'ATACANDO'),
  evading('EDGE', 'FUGINDO DA BORDA'),
  manual('MANUAL', 'CONTROLE MANUAL'),
  fault('FAULT', 'FALHA TRAVADA'),
  otaActive('OTA', 'ATUALIZAÇÃO OTA'),
  unknown('?', 'DESCONHECIDO');

  const RobotState(this.code, this.label);

  final String code;
  final String label;

  /// Estados em que o robô pode estar em movimento (ou prestes a se mover).
  bool get isActive =>
      this == counting ||
      this == searching ||
      this == attacking ||
      this == evading ||
      this == manual;

  /// Estados da operação autônoma (usados nas métricas de detecção).
  bool get isAutonomousMotion =>
      this == searching || this == attacking || this == evading;

  static RobotState? fromCode(String code) {
    for (final s in values) {
      if (s != unknown && s.code == code) return s;
    }
    return null;
  }
}

enum RobotStrategy {
  circular('S1', 'Circular', 'Busca circular: giro contínuo no próprio eixo'),
  zigZag('S2', 'Zigue-Zague', 'Alternância de giros e avanços'),
  aggressive('S3', 'Agressivo', 'Busca mais rápida; ataque central mais forte');

  const RobotStrategy(this.code, this.label, this.description);

  final String code;
  final String label;
  final String description;

  static RobotStrategy? fromCode(String code) {
    for (final s in values) {
      if (s.code == code) return s;
    }
    return null;
  }
}

enum OperationMode {
  automatic('A', 'AUTO', 'Autônomo'),
  manual('M', 'MANUAL', 'Manual');

  const OperationMode(this.code, this.command, this.label);

  /// Letra usada no pacote de Status (`A` ou `M`).
  final String code;

  /// Argumento do comando `MODE,<...>`.
  final String command;
  final String label;

  static OperationMode? fromCode(String code) {
    for (final m in values) {
      if (m.code == code) return m;
    }
    return null;
  }
}
