import 'ble_constants.dart';

/// Pacote da característica Status: `"SEARCH,S1,L0000,A"`.
class RobotStatusModel {
  const RobotStatusModel({
    required this.state,
    required this.strategy,
    required this.mode,
    required this.borderFrontLeft,
    required this.borderFrontRight,
    required this.borderRearLeft,
    required this.borderRearRight,
    required this.timestamp,
    required this.raw,
  });

  final RobotState state;
  final RobotStrategy strategy;
  final OperationMode mode;
  final bool borderFrontLeft;
  final bool borderFrontRight;
  final bool borderRearLeft;
  final bool borderRearRight;

  /// Instante de recepção no celular (o pacote não traz relógio do ESP32).
  final DateTime timestamp;
  final String raw;

  /// Ordem: FE, FD, TE, TD.
  List<bool> get borders =>
      [borderFrontLeft, borderFrontRight, borderRearLeft, borderRearRight];

  bool get anyBorder => borders.contains(true);

  String get borderBits => borders.map((b) => b ? '1' : '0').join();

  factory RobotStatusModel.fromRawString(String raw, {DateTime? receivedAt}) {
    final clean = raw.trim();
    final parts = clean.split(',');
    if (parts.length != 4) {
      throw FormatException('Pacote de status inválido: $raw');
    }

    final state = RobotState.fromCode(parts[0]);
    if (state == null) throw FormatException('Estado inválido: ${parts[0]}');

    final strategy = RobotStrategy.fromCode(parts[1]);
    if (strategy == null) {
      throw FormatException('Estratégia inválida: ${parts[1]}');
    }

    if (!RegExp(r'^L[01]{4}$').hasMatch(parts[2])) {
      throw FormatException('Flags de borda inválidas: ${parts[2]}');
    }
    final lines = parts[2].substring(1);

    final mode = OperationMode.fromCode(parts[3]);
    if (mode == null) throw FormatException('Modo inválido: ${parts[3]}');

    return RobotStatusModel(
      state: state,
      strategy: strategy,
      mode: mode,
      borderFrontLeft: lines[0] == '1',
      borderFrontRight: lines[1] == '1',
      borderRearLeft: lines[2] == '1',
      borderRearRight: lines[3] == '1',
      timestamp: receivedAt ?? DateTime.now(),
      raw: clean,
    );
  }
}

/// Pacote da característica Sensores: `"045,032,999,0000"`.
class RobotSensorModel {
  const RobotSensorModel({
    this.distanceLeftCm,
    this.distanceCenterCm,
    this.distanceRightCm,
    required this.borderFrontLeft,
    required this.borderFrontRight,
    required this.borderRearLeft,
    required this.borderRearRight,
    required this.timestamp,
    required this.raw,
  });

  static const int noTarget = 999;
  static const int minDistanceCm = 20;
  static const int maxDistanceCm = 150;

  /// `null` quando o firmware envia 999 (fora de alcance / sem alvo).
  final int? distanceLeftCm;
  final int? distanceCenterCm;
  final int? distanceRightCm;
  final bool borderFrontLeft;
  final bool borderFrontRight;
  final bool borderRearLeft;
  final bool borderRearRight;
  final DateTime timestamp;
  final String raw;

  /// Ordem: esquerdo, central, direito.
  List<int?> get distances =>
      [distanceLeftCm, distanceCenterCm, distanceRightCm];

  /// Ordem: FE, FD, TE, TD.
  List<bool> get borders =>
      [borderFrontLeft, borderFrontRight, borderRearLeft, borderRearRight];

  String get borderBits => borders.map((b) => b ? '1' : '0').join();

  bool hasTargetWithin(double rangeCm) =>
      distances.any((d) => d != null && d <= rangeCm);

  factory RobotSensorModel.fromRawString(String raw, {DateTime? receivedAt}) {
    final clean = raw.trim();
    final parts = clean.split(',');
    if (parts.length != 4 || !RegExp(r'^[01]{4}$').hasMatch(parts[3])) {
      throw FormatException('Pacote de sensores inválido: $raw');
    }

    int? parseDist(String s) {
      if (!RegExp(r'^\d{3}$').hasMatch(s)) {
        throw FormatException('Distância inválida: $s');
      }
      final val = int.parse(s);
      if (val == noTarget) return null;
      if (val < minDistanceCm || val > maxDistanceCm) {
        throw FormatException('Distância fora da faixa: $s');
      }
      return val;
    }

    final lines = parts[3];
    return RobotSensorModel(
      distanceLeftCm: parseDist(parts[0]),
      distanceCenterCm: parseDist(parts[1]),
      distanceRightCm: parseDist(parts[2]),
      borderFrontLeft: lines[0] == '1',
      borderFrontRight: lines[1] == '1',
      borderRearLeft: lines[2] == '1',
      borderRearRight: lines[3] == '1',
      timestamp: receivedAt ?? DateTime.now(),
      raw: clean,
    );
  }
}

enum ResponseKind { ok, error, config, unknown }

/// Mensagem da característica Resposta (`OK,...`, `ERR,...` ou `CFG,...`).
class RobotResponse {
  RobotResponse._(this.raw, this.kind, this.parts, this.receivedAt);

  factory RobotResponse.parse(String raw, {DateTime? receivedAt}) {
    final clean = raw.trim();
    final parts = clean.split(',');
    final kind = switch (parts.first) {
      'OK' => ResponseKind.ok,
      'ERR' => ResponseKind.error,
      'CFG' => ResponseKind.config,
      _ => ResponseKind.unknown,
    };
    return RobotResponse._(
        clean, kind, List.unmodifiable(parts), receivedAt ?? DateTime.now());
  }

  final String raw;
  final ResponseKind kind;
  final List<String> parts;
  final DateTime receivedAt;

  String? get topic => parts.length > 1 ? parts[1] : null;

  /// Chave em `CFG,<CHAVE>,<VALOR>` ou `OK,CFG,<CHAVE>,<VALOR>`.
  String? get configKey {
    if (kind == ResponseKind.config && parts.length > 1) return parts[1];
    if (kind == ResponseKind.ok && topic == 'CFG' && parts.length > 2) {
      return parts[2];
    }
    return null;
  }

  /// Valor em `CFG,<CHAVE>,<VALOR>` ou `OK,CFG,<CHAVE>,<VALOR>`.
  String? get configValue {
    if (kind == ResponseKind.config && parts.length > 2) {
      return parts.sublist(2).join(',');
    }
    if (kind == ResponseKind.ok && topic == 'CFG' && parts.length > 3) {
      return parts.sublist(3).join(',');
    }
    return null;
  }

  /// Ex.: `START,TEST` para `ERR,START,TEST`.
  String? get errorCode =>
      kind == ResponseKind.error ? parts.skip(1).join(',') : null;

  /// Texto legível para o operador.
  String describe() {
    switch (kind) {
      case ResponseKind.error:
        return errorMessages[errorCode] ?? 'Recusado pelo robô: $raw';
      case ResponseKind.ok:
        return 'Aceito pelo robô: $raw';
      case ResponseKind.config:
        return 'Configuração lida: $raw';
      case ResponseKind.unknown:
        return 'Resposta: $raw';
    }
  }

  static const Map<String, String> errorMessages = {
    'START,LINK': 'Partida recusada: o firmware não reconhece o link BLE.',
    'START,STATE': 'Partida recusada: o robô precisa estar em STOP.',
    'START,ESC': 'Partida recusada: a ESC não foi inicializada.',
    'START,TEST':
        'Partida recusada: modo TEST ativo (motores bloqueados). Desative TEST na Configuração.',
    'START,EDGE':
        'Partida recusada: borda dupla detectada. Reposicione o robô sobre o piso preto.',
    'CFG,STATE':
        'Ajuste recusado: só é permitido com o robô em STOP e sem falha.',
    'CFG,KEY': 'Ajuste recusado: chave desconhecida pelo firmware.',
    'CFG,RANGE': 'Ajuste recusado: valor fora do limite aceito.',
    'CFG,FORMAT': 'Ajuste recusado: formato de valor inválido.',
    'CFG,SAVE': 'Falha ao salvar na memória NVS do robô.',
    'MODE,STATE': 'Troca de modo recusada: o robô precisa estar em STOP.',
    'STRAT,STATE':
        'Troca de estratégia recusada: o robô precisa estar em STOP.',
    'CMD,UNKNOWN': 'Comando não reconhecido pelo firmware.',
  };
}

typedef ResponseMatcher = bool Function(RobotResponse response);

/// Decide quais notificações da característica Resposta pertencem a [command].
///
/// A característica guarda só a última resposta, por isso o app envia um
/// comando com resposta por vez e usa este filtro para ignorar mensagens
/// de outros comandos (por exemplo um `OK,STOP` prioritário).
ResponseMatcher responseMatcherFor(String command) {
  final parts = command.trim().toUpperCase().split(',');
  final head = parts.first;
  final key = parts.length > 1 ? parts[1] : '';

  bool isCmdError(RobotResponse r) =>
      r.kind == ResponseKind.error && r.topic == 'CMD';
  bool topicIs(RobotResponse r, String t) =>
      (r.kind == ResponseKind.ok || r.kind == ResponseKind.error) &&
      r.topic == t;
  bool isCfgError(RobotResponse r) =>
      r.kind == ResponseKind.error && r.topic == 'CFG';

  switch (head) {
    case 'START':
    case 'INICIAR':
      return (r) => topicIs(r, 'START') || isCmdError(r);
    case 'STOP':
    case 'PARAR':
      return (r) => topicIs(r, 'STOP') || isCmdError(r);
    case 'S1':
    case 'S2':
    case 'S3':
    case '1':
    case '2':
    case '3':
      return (r) => topicIs(r, 'STRAT') || isCmdError(r);
    case 'MODE':
      return (r) => topicIs(r, 'MODE') || isCmdError(r);
    case 'STATUS':
      return (r) => topicIs(r, 'STATUS') || isCmdError(r);
    case 'GETCFG':
      return (r) =>
          (r.kind == ResponseKind.config && r.topic == key) ||
          isCfgError(r) ||
          isCmdError(r);
    case 'SET':
      return (r) =>
          (r.kind == ResponseKind.ok &&
              r.topic == 'CFG' &&
              r.configKey == key) ||
          isCfgError(r) ||
          isCmdError(r);
    case 'RESETCFG':
      return (r) => topicIs(r, 'RESETCFG') || isCfgError(r) || isCmdError(r);
    default:
      return (r) => r.kind != ResponseKind.unknown;
  }
}

/// Converte acelerador [throttle] e direção [steering] (−100..100) em
/// velocidades das rodas: `E = clamp(T + G)`, `D = clamp(T − G)`.
(int left, int right) mixDrive(int throttle, int steering) {
  final t = throttle.clamp(-100, 100);
  final g = steering.clamp(-100, 100);
  return ((t + g).clamp(-100, 100), (t - g).clamp(-100, 100));
}

String driveCommand(int left, int right) =>
    'DRIVE,${left.clamp(-100, 100)},${right.clamp(-100, 100)}';
