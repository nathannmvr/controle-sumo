import 'dart:async';
import 'dart:math' as math;

import '../core/ble_constants.dart';
import '../core/config_keys.dart';
import '../core/protocol.dart';
import 'robot_link.dart';

/// Robô simulado para o modo demonstração.
///
/// Imita o protocolo do firmware (comandos, respostas `OK`/`ERR`/`CFG`,
/// Status e Sensores a cada 500 ms) e uma física simples: dojo circular,
/// adversário que anda devagar, Sharp com cone de visão e TCRT5000 nos cantos.
class SimulatedRobot implements RobotLink {
  SimulatedRobot({math.Random? random}) : _rng = random ?? math.Random();

  static const String deviceName = 'SIMULADOR';

  /// Raio do dojo (154 cm de diâmetro) e largura da linha branca.
  static const double dojoRadius = 77;
  static const double lineWidth = 5;

  /// Velocidade linear de uma roda a 100 %.
  static const double maxWheelSpeed = 120; // cm/s
  static const double wheelBase = 16; // cm
  static const double halfLength = 10; // cm (centro → frente)
  static const double halfWidth = 9; // cm
  static const double opponentRadius = 9; // cm

  static const List<double> _sharpAngles = [0.44, 0.0, -0.44]; // esq, cen, dir (rad)
  static const double _sharpCone = 0.17; // ±10°

  final math.Random _rng;

  final _statusController = StreamController<RobotStatusModel>.broadcast();
  final _sensorController = StreamController<RobotSensorModel>.broadcast();
  final _responseController = StreamController<RobotResponse>.broadcast();
  final _parseErrorController = StreamController<String>.broadcast();
  final _linkLostController = StreamController<void>.broadcast();

  bool _connected = false;
  Timer? _stepTimer;
  Timer? _telemetryTimer;
  DateTime _lastStep = DateTime.now();

  RobotState _state = RobotState.stopped;
  OperationMode _mode = OperationMode.automatic;
  RobotStrategy _strategy = RobotStrategy.circular;
  final Map<String, String> _cfg = _defaults();

  DateTime _countUntil = DateTime.now();
  DateTime _lastDrive = DateTime.now();
  int _driveLeft = 0;
  int _driveRight = 0;

  // Pose do robô (cm, rad). Frente = (cos h, sin h).
  double _x = 0;
  double _y = -35;
  double _heading = math.pi / 2;

  // Adversário.
  double _ox = 0;
  double _oy = 35;
  double _oHeading = 0;

  // Comportamento autônomo.
  DateTime _stateSince = DateTime.now();
  DateTime? _lastSeen;
  int _lastSide = 0; // -1 esq, 0 centro, 1 dir
  DateTime _evadeMoveUntil = DateTime.now();
  DateTime _evadeTurnUntil = DateTime.now();
  double _evadeSign = -1; // -1 recua, +1 avança
  double _evadeTurn = 1; // 1 gira à direita, -1 à esquerda

  List<bool> _edges = const [false, false, false, false];
  List<int?> _dist = const [null, null, null];
  String? _lastSignature;
  String _lastResponse = '';

  static Map<String, String> _defaults() =>
      {for (final k in configKeys) k.key: k.defaultValue};

  // ------------------------------------------------------- RobotLink

  @override
  Stream<RobotStatusModel> get statusStream => _statusController.stream;
  @override
  Stream<RobotSensorModel> get sensorStream => _sensorController.stream;
  @override
  Stream<RobotResponse> get responseStream => _responseController.stream;
  @override
  Stream<String> get parseErrors => _parseErrorController.stream;
  @override
  Stream<void> get linkLost => _linkLostController.stream;
  @override
  bool get isConnected => _connected;

  RobotState get state => _state;

  Future<void> connect() async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    _connected = true;
    _lastStep = DateTime.now();
    _lastSignature = null;
    _stepTimer = Timer.periodic(const Duration(milliseconds: 50), (_) => _step());
    _telemetryTimer = Timer.periodic(BleConstants.statusPeriod, (_) => _publish());
    _updateSensors();
    _publish();
  }

  @override
  Future<void> ensureBond() async {}

  @override
  Future<void> write(String command, {int timeoutSeconds = 15}) async {
    if (!_connected) throw StateError('Robô não conectado.');
    await Future<void>.delayed(const Duration(milliseconds: 12));
    if (!_connected) throw StateError('Robô não conectado.');
    _handle(command.trim().toUpperCase());
  }

  @override
  Future<void> readResponse() async {
    if (_connected && _lastResponse.isNotEmpty) {
      _responseController.add(RobotResponse.parse(_lastResponse));
    }
  }

  @override
  Future<int?> readRssi() async =>
      _connected ? -52 - _rng.nextInt(12) : null;

  @override
  Future<void> disconnect() async {
    if (!_connected) return;
    _stopTimers();
    _connected = false;
    _applyLinkLossRules();
  }

  /// Simula a queda do link BLE (como se o robô saísse do alcance).
  void simulateLinkLoss() {
    if (!_connected) return;
    _stopTimers();
    _connected = false;
    _applyLinkLossRules();
    _linkLostController.add(null);
  }

  void _applyLinkLossRules() {
    // Manual: dead-man para. Autônomo: para se BLEFS=1.
    if (_state == RobotState.manual ||
        _state == RobotState.counting ||
        (_state.isAutonomousMotion && _cfg['BLEFS'] == '1')) {
      _setState(RobotState.stopped);
    }
  }

  void _stopTimers() {
    _stepTimer?.cancel();
    _telemetryTimer?.cancel();
    _stepTimer = null;
    _telemetryTimer = null;
  }

  // ------------------------------------------------------- comandos

  void _respond(String message) {
    _lastResponse = message;
    Future<void>.delayed(const Duration(milliseconds: 15), () {
      if (_connected) _responseController.add(RobotResponse.parse(message));
    });
  }

  void _handle(String cmd) {
    final parts = cmd.split(',');
    final head = parts.first;
    final stopped = _state == RobotState.stopped;
    switch (head) {
      case 'START':
      case 'INICIAR':
        if (!stopped) return _respond('ERR,START,STATE');
        if (_cfg['TEST'] == '1') return _respond('ERR,START,TEST');
        if (_edges.where((e) => e).length >= 2) return _respond('ERR,START,EDGE');
        if (_mode == OperationMode.manual) {
          _lastDrive = DateTime.now();
          _driveLeft = _driveRight = 0;
          _setState(RobotState.manual);
          _respond('OK,START,MANUAL');
        } else {
          _countUntil = DateTime.now().add(const Duration(seconds: 3));
          _setState(RobotState.counting);
          _respond('OK,START,COUNT');
        }
      case 'STOP':
      case 'PARAR':
        _driveLeft = _driveRight = 0;
        _setState(RobotState.stopped);
        _respond('OK,STOP,STOP');
      case 'S1' || 'S2' || 'S3' || '1' || '2' || '3':
        if (!stopped) return _respond('ERR,STRAT,STATE');
        final code = head.startsWith('S') ? head : 'S$head';
        _strategy = RobotStrategy.fromCode(code)!;
        _respond('OK,STRAT,$code');
      case 'MODE':
        final mode = parts.length == 2
            ? switch (parts[1]) {
                'AUTO' => OperationMode.automatic,
                'MANUAL' => OperationMode.manual,
                _ => null,
              }
            : null;
        if (mode == null) return _respond('ERR,CMD,UNKNOWN');
        if (!stopped) return _respond('ERR,MODE,STATE');
        _mode = mode;
        _respond('OK,MODE,${mode.command}');
      case 'DRIVE':
        final l = parts.length == 3 ? int.tryParse(parts[1]) : null;
        final r = parts.length == 3 ? int.tryParse(parts[2]) : null;
        if (l == null || r == null || l.abs() > 100 || r.abs() > 100) {
          return _respond('ERR,CMD,UNKNOWN');
        }
        if (_state == RobotState.manual) {
          _driveLeft = l;
          _driveRight = r;
          _lastDrive = DateTime.now();
        }
      case 'GETCFG':
        final key = parts.length == 2 ? parts[1] : '';
        final value = _cfg[key];
        if (value == null) return _respond('ERR,CFG,KEY');
        _respond('CFG,$key,$value');
      case 'SET':
        if (parts.length != 3) return _respond('ERR,CFG,FORMAT');
        if (!stopped) return _respond('ERR,CFG,STATE');
        final spec = configSpecFor(parts[1]);
        if (spec == null) return _respond('ERR,CFG,KEY');
        final value = spec.parse(parts[2]);
        if (value == null) return _respond('ERR,CFG,FORMAT');
        if (spec.validate(parts[2]) != null) return _respond('ERR,CFG,RANGE');
        if (spec.key == 'RMIN' && value > _num('RMAX')) return _respond('ERR,CFG,RANGE');
        if (spec.key == 'RMAX' && value < _num('RMIN')) return _respond('ERR,CFG,RANGE');
        final normalized = spec.normalize(parts[2]);
        _cfg[spec.key] = normalized;
        _respond('OK,CFG,${spec.key},$normalized');
      case 'RESETCFG':
        if (!stopped) return _respond('ERR,CFG,STATE');
        _cfg
          ..clear()
          ..addAll(_defaults());
        _mode = OperationMode.automatic;
        _strategy = RobotStrategy.circular;
        _respond('OK,RESETCFG');
      case 'STATUS':
        _respond('OK,STATUS');
        _lastSignature = null;
        _publish();
      default:
        _respond('ERR,CMD,UNKNOWN');
    }
    _publishIfChanged();
  }

  double _num(String key) => double.parse(_cfg[key]!);

  void _setState(RobotState s) {
    if (_state == s) return;
    _state = s;
    _stateSince = DateTime.now();
  }

  // ------------------------------------------------------- simulação

  void _step() {
    final now = DateTime.now();
    final dt = math.min(0.2, now.difference(_lastStep).inMicroseconds / 1e6);
    _lastStep = now;

    _moveOpponent(dt);

    var left = 0.0;
    var right = 0.0;
    switch (_state) {
      case RobotState.counting:
        if (!now.isBefore(_countUntil)) {
          if (_mode == OperationMode.manual) {
            _lastDrive = now;
            _driveLeft = _driveRight = 0;
            _setState(RobotState.manual);
          } else {
            _setState(RobotState.searching);
          }
        }
      case RobotState.manual:
        if (now.difference(_lastDrive) > BleConstants.firmwareDeadman) {
          _driveLeft = _driveRight = 0;
          _setState(RobotState.stopped);
        } else {
          final limit = _num('MANUAL');
          left = _driveLeft * limit / 100;
          right = _driveRight * limit / 100;
        }
      case RobotState.searching:
      case RobotState.attacking:
      case RobotState.evading:
        (left, right) = _autonomous(now);
      default:
        break;
    }

    _integrate(left, right, dt);
    _updateSensors();

    if (_edges.contains(true)) {
      if (_state == RobotState.manual) {
        // Borda no manual: neutro e falha travada.
        _driveLeft = _driveRight = 0;
        _setState(RobotState.fault);
      } else if (_state == RobotState.searching || _state == RobotState.attacking) {
        _startEvade(now);
      }
    }
    _publishIfChanged();
  }

  (double, double) _autonomous(DateTime now) {
    if (_state == RobotState.evading) {
      final s = _num('ESCAPE');
      if (now.isBefore(_evadeMoveUntil)) return (s * _evadeSign, s * _evadeSign);
      if (now.isBefore(_evadeTurnUntil)) return (s * _evadeTurn, -s * _evadeTurn);
      _setState(RobotState.searching);
    }

    final range = _num('RANGE');
    bool seen(int i) => _dist[i] != null && _dist[i]! <= range;
    if (seen(0) || seen(1) || seen(2)) {
      _lastSeen = now;
      _lastSide = seen(1) ? 0 : (seen(0) ? -1 : 1);
      _setState(RobotState.attacking);
    } else if (_state == RobotState.attacking &&
        _lastSeen != null &&
        now.difference(_lastSeen!).inMilliseconds <= _num('MEMORY')) {
      // Persistência: segue o último lado visto.
    } else {
      _setState(RobotState.searching);
    }

    if (_state == RobotState.attacking) {
      final attack = _strategy == RobotStrategy.aggressive ? _num('AGG') : _num('ATTACK');
      final align = _num('ALIGN');
      return switch (_lastSide) {
        0 => (attack, attack),
        -1 => (-align * 0.4, align),
        _ => (align, -align * 0.4),
      };
    }

    final search = _num('SEARCH');
    switch (_strategy) {
      case RobotStrategy.circular:
        return (search, -search);
      case RobotStrategy.zigZag:
        final ms = now.difference(_stateSince).inMilliseconds;
        final cycle = ms ~/ 1200;
        final phase = ms % 1200;
        final dir = cycle.isEven ? 1.0 : -1.0;
        return phase < 500 ? (search * dir, -search * dir) : (search, search);
      case RobotStrategy.aggressive:
        final s = math.min(100.0, search * 1.6);
        return (s, -s);
    }
  }

  void _startEvade(DateTime now) {
    final front = _edges[0] || _edges[1];
    _evadeSign = front ? -1 : 1;
    // Gira para longe do lado que viu a linha.
    final leftSide = _edges[0] || _edges[2];
    _evadeTurn = leftSide ? 1 : -1;
    final rmin = _num('RMIN');
    final rmax = _num('RMAX');
    final move = rmin + _rng.nextDouble() * (rmax - rmin);
    _evadeMoveUntil = now.add(Duration(milliseconds: move.round()));
    _evadeTurnUntil = _evadeMoveUntil.add(Duration(milliseconds: _num('TURN').round()));
    _setState(RobotState.evading);
  }

  void _integrate(double left, double right, double dt) {
    final vl = left / 100 * maxWheelSpeed;
    final vr = right / 100 * maxWheelSpeed;
    final v = (vl + vr) / 2;
    final w = (vl - vr) / wheelBase; // esquerda mais rápida → gira à direita
    _heading -= w * dt;
    _x += v * math.cos(_heading) * dt;
    _y += v * math.sin(_heading) * dt;

    // Não deixa o robô "cair" do dojo na simulação.
    final r = math.sqrt(_x * _x + _y * _y);
    const limit = dojoRadius + 2;
    if (r > limit) {
      _x *= limit / r;
      _y *= limit / r;
    }

    // Empurra o adversário ao encostar nele.
    final dx = _ox - _x;
    final dy = _oy - _y;
    final d = math.sqrt(dx * dx + dy * dy);
    const contact = halfLength + opponentRadius;
    if (d < contact && d > 0.01) {
      final push = contact - d;
      _ox += dx / d * push;
      _oy += dy / d * push;
    }
    if (math.sqrt(_ox * _ox + _oy * _oy) > dojoRadius + opponentRadius) {
      _respawnOpponent();
    }
  }

  void _moveOpponent(double dt) {
    _oHeading += (_rng.nextDouble() - 0.5) * 2.0 * dt;
    const speed = 12.0; // cm/s
    final nx = _ox + speed * math.cos(_oHeading) * dt;
    final ny = _oy + speed * math.sin(_oHeading) * dt;
    if (math.sqrt(nx * nx + ny * ny) > dojoRadius - 20) {
      // Volta para o centro.
      _oHeading = math.atan2(-_oy, -_ox) + (_rng.nextDouble() - 0.5);
      return;
    }
    _ox = nx;
    _oy = ny;
  }

  void _respawnOpponent() {
    final a = _rng.nextDouble() * 2 * math.pi;
    final r = _rng.nextDouble() * (dojoRadius - 30);
    _ox = r * math.cos(a);
    _oy = r * math.sin(a);
    _oHeading = _rng.nextDouble() * 2 * math.pi;
  }

  static double _wrap(double a) {
    while (a > math.pi) {
      a -= 2 * math.pi;
    }
    while (a < -math.pi) {
      a += 2 * math.pi;
    }
    return a;
  }

  void _updateSensors() {
    final c = math.cos(_heading);
    final s = math.sin(_heading);

    // Sharp: medidos a partir da frente do robô.
    final fx = _x + c * halfLength;
    final fy = _y + s * halfLength;
    final dx = _ox - fx;
    final dy = _oy - fy;
    final centerDist = math.sqrt(dx * dx + dy * dy);
    final bearing = _wrap(math.atan2(dy, dx) - _heading);
    final angularRadius = math.atan2(opponentRadius, math.max(centerDist, 1));
    final surface = centerDist - opponentRadius;
    _dist = [
      for (final a in _sharpAngles)
        (_wrap(bearing - a).abs() <= _sharpCone + angularRadius &&
                surface <= RobotSensorModel.maxDistanceCm)
            ? math.max(RobotSensorModel.minDistanceCm, surface.round())
            : null,
    ];

    // TCRT5000: FE, FD, TE, TD (lateral positivo = esquerda).
    const corners = [
      (halfLength, halfWidth),
      (halfLength, -halfWidth),
      (-halfLength, halfWidth),
      (-halfLength, -halfWidth),
    ];
    _edges = [
      for (final (px, py) in corners)
        math.sqrt(math.pow(_x + c * px - s * py, 2) + math.pow(_y + s * px + c * py, 2)) >=
            dojoRadius - lineWidth,
    ];
  }

  String _statusText() {
    final bits = _edges.map((e) => e ? '1' : '0').join();
    return '${_state.code},${_strategy.code},L$bits,${_mode.code}';
  }

  String _sensorText() {
    String d(int? v) => (v ?? RobotSensorModel.noTarget).toString().padLeft(3, '0');
    final bits = _edges.map((e) => e ? '1' : '0').join();
    return '${d(_dist[0])},${d(_dist[1])},${d(_dist[2])},$bits';
  }

  /// Firmware notifica logo quando estado, modo, estratégia ou bordas mudam.
  void _publishIfChanged() {
    if (_statusText() != _lastSignature) _publish();
  }

  void _publish() {
    if (!_connected) return;
    final status = _statusText();
    _lastSignature = status;
    try {
      _statusController.add(RobotStatusModel.fromRawString(status));
      _sensorController.add(RobotSensorModel.fromRawString(_sensorText()));
    } on FormatException catch (e) {
      _parseErrorController.add(e.message);
    }
  }

  Future<void> dispose() async {
    _stopTimers();
    _connected = false;
    await _statusController.close();
    await _sensorController.close();
    await _responseController.close();
    await _parseErrorController.close();
    await _linkLostController.close();
  }
}
