import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../core/ble_constants.dart';
import '../core/protocol.dart';
import '../data/robot_link.dart';
import '../data/simulated_robot.dart';
import '../data/sumo_ble_service.dart';

enum LinkPhase { disconnected, connecting, pairing, ready }

extension LinkPhaseLabel on LinkPhase {
  String get label => switch (this) {
        LinkPhase.disconnected => 'DESCONECTADO',
        LinkPhase.connecting => 'CONECTANDO…',
        LinkPhase.pairing => 'PAREANDO…',
        LinkPhase.ready => 'CONECTADO',
      };
}

/// Resultado de um comando: aceitação pelo firmware (Resposta) e, quando
/// aplicável, confirmação da mudança pela característica Status.
class CommandOutcome {
  const CommandOutcome({
    required this.command,
    required this.success,
    required this.message,
    this.response,
    this.statusConfirmed = false,
  });

  const CommandOutcome.failure(this.command, this.message)
      : success = false,
        response = null,
        statusConfirmed = false;

  final String command;
  final bool success;
  final String message;
  final RobotResponse? response;
  final bool statusConfirmed;
}

class LogLine {
  const LogLine(this.at, this.direction, this.text);

  final DateTime at;

  /// `→` enviado, `←` recebido, `•` informação, `!` erro.
  final String direction;
  final String text;
}

class PairingException implements Exception {
  const PairingException(this.message);
  final String message;
  @override
  String toString() => message;
}

String describeError(Object? e) {
  if (e is PairingException) return e.message;
  if (e is FlutterBluePlusException) {
    final d = (e.description ?? '').toLowerCase();
    if (d.contains('auth') ||
        d.contains('encrypt') ||
        d.contains('bond') ||
        d.contains('pair')) {
      return 'Falha de autenticação BLE: conclua o pareamento com o PIN exibido no Monitor Serial.';
    }
    return 'Erro BLE (${e.function}): ${e.description ?? e.code}';
  }
  if (e is StateError) return e.message;
  if (e is TimeoutException) return 'Tempo esgotado aguardando o robô.';
  return '$e';
}

/// Estado do robô e da conexão (camada de estado da arquitetura).
class RobotController extends ChangeNotifier {
  RobotController(this._real, this._sim) {
    for (final RobotLink link in [_real, _sim]) {
      _subs.add(link.statusStream.listen(_onStatus));
      _subs.add(link.sensorStream.listen(_onSensors));
      _subs.add(link.responseStream.listen(_onResponse));
      _subs.add(link.parseErrors.listen((e) => _log('!', e)));
      _subs.add(link.linkLost.listen((_) => _onLinkLost()));
    }
    _staleTimer = Timer.periodic(
        const Duration(milliseconds: 250), (_) => _checkStale());
  }

  final SumoBleService _real;
  final SimulatedRobot _sim;
  bool _demo = false;

  /// Link ativo: BLE real ou simulador do modo demonstração.
  RobotLink get _ble => _demo ? _sim : _real;

  /// Conectado ao robô simulado (nenhum robô real envolvido).
  bool get isDemo => _demo;
  final List<StreamSubscription<Object?>> _subs = [];
  Timer? _staleTimer;
  Timer? _rssiTimer;
  Future<CommandOutcome?>? _telemetryRefresh;
  DateTime? _lastTelemetryRefresh;
  bool _rssiReadInFlight = false;
  bool _disposed = false;

  LinkPhase _phase = LinkPhase.disconnected;
  BluetoothDevice? _lastDevice;
  String deviceName = BleConstants.deviceName;
  String? deviceId;
  String? errorMessage;
  bool _cancelConnect = false;

  RobotStatusModel? _status;
  RobotSensorModel? _sensors;
  int? _rssi;
  RobotResponse? _lastResponse;
  bool _lastStale = true;
  int disconnectCount = 0;

  static const int historyCapacity = 60; // ~30 s a 2 Hz
  final List<RobotSensorModel> _history = [];
  final List<LogLine> _logs = [];
  final Set<String> _busy = {};

  Future<void> _queue = Future<void>.value();
  bool _driveInFlight = false;
  (int, int)? lastDrive;

  final _readyController = StreamController<void>.broadcast();
  final _stopController = StreamController<void>.broadcast();
  final _linkLostController = StreamController<void>.broadcast();

  // ------------------------------------------------------------ getters

  LinkPhase get phase => _phase;
  bool get isReady => _phase == LinkPhase.ready;
  bool get isConnecting =>
      _phase == LinkPhase.connecting || _phase == LinkPhase.pairing;
  bool get canReconnect =>
      (_lastDevice != null || _demo) &&
      !isConnecting &&
      (!isReady || isStale);

  RobotStatusModel? get status => _status;
  RobotSensorModel? get sensors => _sensors;
  int? get rssi => _rssi;
  RobotResponse? get lastResponse => _lastResponse;
  List<RobotSensorModel> get sensorHistory => List.unmodifiable(_history);
  List<LogLine> get logs => List.unmodifiable(_logs);

  /// Sem notificação de Status há mais de 1,5 s.
  bool get isStale {
    final s = _status;
    return s == null ||
        DateTime.now().difference(s.timestamp) > BleConstants.statusStaleAfter;
  }

  /// Conectado, pareado e com telemetria recente.
  bool get canOperate => isReady && !isStale;

  /// Pronto para receber START, troca de modo/estratégia e ajustes.
  bool get isStopped => canOperate && _status?.state == RobotState.stopped;

  bool isBusy(String head) => _busy.contains(head);
  bool get isRefreshingTelemetry => _telemetryRefresh != null;

  /// Emite quando a conexão fica pronta (após pareamento).
  Stream<void> get readyEvents => _readyController.stream;

  /// Emite quando o operador pede STOP (o controle manual para de enviar).
  Stream<void> get stopRequests => _stopController.stream;

  /// Emite quando o link cai sem pedido do operador.
  Stream<void> get linkLostEvents => _linkLostController.stream;

  /// Status/Sensores recebidos do link ativo (real ou simulado).
  Stream<RobotStatusModel> get statusEvents => _statusOut.stream;
  Stream<RobotSensorModel> get sensorEvents => _sensorOut.stream;
  final _statusOut = StreamController<RobotStatusModel>.broadcast();
  final _sensorOut = StreamController<RobotSensorModel>.broadcast();

  // --------------------------------------------------------- conexão

  Future<bool> connect(BluetoothDevice device, String name) {
    _lastDevice = device;
    deviceId = device.remoteId.str;
    return _connectFlow(
        demo: false, name: name, open: () => _real.connect(device));
  }

  /// Modo demonstração: conecta ao robô simulado dentro do app.
  Future<bool> connectDemo() {
    deviceId = 'demo';
    return _connectFlow(
        demo: true, name: SimulatedRobot.deviceName, open: _sim.connect);
  }

  /// Só no modo demonstração: simula a queda do link BLE.
  void simulateLinkLoss() {
    if (_demo) _sim.simulateLinkLoss();
  }

  Future<bool> _connectFlow({
    required bool demo,
    required String name,
    required Future<void> Function() open,
  }) async {
    if (isConnecting) return false;
    // Garante que o outro link não fique aberto.
    try {
      await (demo ? _real : _sim).disconnect();
    } catch (_) {}
    _demo = demo;
    _cancelConnect = false;
    deviceName = name;
    errorMessage = null;
    _resetTelemetry();
    _setPhase(LinkPhase.connecting);
    _log('•', 'Conectando a $name');
    try {
      await open();
      _checkCancel();
      _setPhase(LinkPhase.pairing);
      await _ble.ensureBond();
      _checkCancel();
      await _authenticate();
      _checkCancel();
      _setPhase(LinkPhase.ready);
      _log('•', 'Conectado e autenticado');
      _startRssi();
      _readyController.add(null);
      return true;
    } catch (e) {
      errorMessage = _cancelConnect ? 'Conexão cancelada.' : describeError(e);
      _log('!', errorMessage!);
      try {
        await _ble.disconnect();
      } catch (_) {}
      _setPhase(LinkPhase.disconnected);
      return false;
    }
  }

  Future<bool> reconnect() async {
    if (_demo) return connectDemo();
    final d = _lastDevice;
    if (d == null) return false;
    return connect(d, deviceName);
  }

  Future<void> cancelConnect() async {
    _cancelConnect = true;
    try {
      await _ble.disconnect();
    } catch (_) {}
  }

  Future<void> disconnect() async {
    _stopController.add(null);
    _stopRssi();
    await _ble.disconnect();
    if (_phase != LinkPhase.disconnected) {
      _log('•', 'Desconectado pelo operador');
      _setPhase(LinkPhase.disconnected);
    }
  }

  void _checkCancel() {
    if (_cancelConnect) throw StateError('Conexão cancelada.');
  }

  /// A característica Comando exige pareamento autenticado: a primeira
  /// escrita (STATUS, inofensivo) dispara o diálogo de PIN do sistema.
  Future<void> _authenticate() async {
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await _exchange('STATUS',
            responseTimeout: const Duration(seconds: 3),
            writeTimeoutSeconds: 90);
        return;
      } catch (e) {
        lastError = e;
        if (_cancelConnect || !_ble.isConnected) break;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    throw PairingException(
      'Pareamento não concluído. Digite no diálogo do sistema o PIN de 6 dígitos '
      'exibido no Monitor Serial USB do robô. Se o robô foi regravado e o vínculo '
      'antigo falhar, remova ${BleConstants.deviceName} dos dispositivos Bluetooth '
      'do celular e tente de novo. (${describeError(lastError)})',
    );
  }

  void _onLinkLost() {
    if (_phase == LinkPhase.disconnected) return;
    _stopRssi();
    disconnectCount++;
    _log('!', 'Conexão BLE perdida');
    _setPhase(LinkPhase.disconnected);
    _linkLostController.add(null);
  }

  // --------------------------------------------------------- comandos

  /// Envia STOP com prioridade (fora da fila de comandos).
  Future<CommandOutcome> stop() {
    _stopController.add(null);
    return _command('STOP',
        priority: true,
        busyKey: 'STOP',
        confirm: (s) => s.state == RobotState.stopped);
  }

  Future<CommandOutcome> start() {
    if (!isStopped) {
      return Future.value(const CommandOutcome.failure(
          'START', 'START só é aceito com o robô em STOP e telemetria recente.'));
    }
    return _command('START',
        busyKey: 'START',
        confirm: (s) =>
            s.state != RobotState.stopped && s.state != RobotState.fault);
  }

  Future<CommandOutcome> setMode(OperationMode mode) => _command(
        'MODE,${mode.command}',
        busyKey: 'MODE',
        confirm: (s) => s.mode == mode,
      );

  Future<CommandOutcome> setStrategy(RobotStrategy strategy) => _command(
        strategy.code,
        busyKey: 'STRAT',
        confirm: (s) => s.strategy == strategy,
      );

  Future<CommandOutcome> requestStatus() =>
      _command('STATUS', busyKey: 'STATUS');

  /// Solicita um Status para recuperar notificações BLE perdidas.
  /// A recuperação automática respeita um intervalo para não sobrecarregar o link.
  Future<CommandOutcome?> refreshTelemetry({bool force = false}) {
    if (_disposed || !isReady) return Future.value(null);
    final current = _telemetryRefresh;
    if (current != null) return current;

    final now = DateTime.now();
    final last = _lastTelemetryRefresh;
    if (!force &&
        last != null &&
        now.difference(last) < const Duration(seconds: 5)) {
      return Future.value(null);
    }

    _lastTelemetryRefresh = now;
    late final Future<CommandOutcome?> refresh;
    refresh = requestStatus().whenComplete(() {
      if (identical(_telemetryRefresh, refresh)) {
        _telemetryRefresh = null;
        if (!_disposed) notifyListeners();
      }
    });
    _telemetryRefresh = refresh;
    notifyListeners();
    return refresh;
  }

  Future<CommandOutcome> getConfig(String key) =>
      _command('GETCFG,$key', log: false);

  Future<CommandOutcome> setConfig(String key, String value) =>
      _command('SET,$key,$value',
          busyKey: 'SET', responseTimeout: const Duration(seconds: 4));

  Future<CommandOutcome> resetConfig() => _command('RESETCFG',
      busyKey: 'RESETCFG', responseTimeout: const Duration(seconds: 5));

  /// Envia `DRIVE` sem esperar resposta (o firmware não responde a DRIVE
  /// válido). Descarta o pacote se o anterior ainda estiver sendo escrito,
  /// exceto quando [force] (pacote neutro ao soltar o dead-man).
  void sendDrive(int left, int right, {bool force = false}) {
    if (!isReady) return;
    if (_driveInFlight && !force) return;
    _driveInFlight = true;
    lastDrive = (left, right);
    _driveWrite(driveCommand(left, right));
  }

  Future<void> _driveWrite(String command) async {
    try {
      await _ble.write(command, timeoutSeconds: 2);
    } catch (e) {
      _log('!', 'Falha ao enviar DRIVE: ${describeError(e)}');
    } finally {
      _driveInFlight = false;
    }
  }

  Future<CommandOutcome> _command(
    String command, {
    bool priority = false,
    String? busyKey,
    bool log = true,
    bool Function(RobotStatusModel s)? confirm,
    Duration responseTimeout = const Duration(milliseconds: 2500),
  }) {
    Future<CommandOutcome> job() async {
      if (!isReady) {
        return CommandOutcome.failure(command, 'Robô não conectado.');
      }
      if (busyKey != null) {
        _busy.add(busyKey);
        notifyListeners();
      }
      try {
        // Arma a espera pelo Status antes de escrever para não perdê-lo.
        final statusWaiter = confirm == null
            ? null
            : _waitStatus(confirm, responseTimeout + const Duration(seconds: 2));
        final resp = await _exchange(command,
            responseTimeout: responseTimeout, log: log);
        if (resp == null) {
          return CommandOutcome.failure(
              command, 'Sem resposta do robô para $command (tempo esgotado).');
        }
        if (resp.kind == ResponseKind.error) {
          return CommandOutcome(
              command: command,
              success: false,
              response: resp,
              message: resp.describe());
        }
        var confirmed = false;
        if (statusWaiter != null) confirmed = await statusWaiter;
        final String message;
        if (confirm == null) {
          message = 'Aceito: ${resp.raw}';
        } else if (confirmed) {
          message = 'Confirmado pelo status: ${_status?.state.code ?? ''}';
        } else {
          message = 'Aceito (${resp.raw}), mas o status ainda não confirmou.';
        }
        return CommandOutcome(
          command: command,
          success: true,
          response: resp,
          statusConfirmed: confirmed,
          message: message,
        );
      } catch (e) {
        final msg = describeError(e);
        _log('!', '$command: $msg');
        return CommandOutcome.failure(command, msg);
      } finally {
        if (busyKey != null) {
          _busy.remove(busyKey);
          notifyListeners();
        }
      }
    }

    return priority ? job() : _enqueue(job);
  }

  /// Escreve [command] e aguarda a resposta correspondente na
  /// característica Resposta. Retorna `null` se não houver resposta.
  Future<RobotResponse?> _exchange(
    String command, {
    Duration responseTimeout = const Duration(milliseconds: 2500),
    int writeTimeoutSeconds = 15,
    bool log = true,
  }) async {
    final matcher = responseMatcherFor(command);
    final completer = Completer<RobotResponse?>();
    final sub = _ble.responseStream.listen((r) {
      if (!completer.isCompleted && matcher(r)) completer.complete(r);
    });
    try {
      if (log) _log('→', command);
      await _ble.write(command, timeoutSeconds: writeTimeoutSeconds);
      var result = await completer.future
          .timeout(responseTimeout, onTimeout: () => null);
      if (result == null && _ble.isConnected) {
        // A notificação pode ter se perdido: relê a característica.
        await _ble.readResponse();
        result = await completer.future
            .timeout(const Duration(milliseconds: 500), onTimeout: () => null);
      }
      return result;
    } finally {
      await sub.cancel();
    }
  }

  Future<bool> _waitStatus(
      bool Function(RobotStatusModel s) predicate, Duration timeout) {
    final completer = Completer<bool>();
    final sub = _statusOut.stream.listen((s) {
      if (!completer.isCompleted && predicate(s)) completer.complete(true);
    });
    return completer.future
        .timeout(timeout, onTimeout: () => false)
        .whenComplete(sub.cancel);
  }

  Future<T> _enqueue<T>(Future<T> Function() job) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await job());
      } catch (e, s) {
        completer.completeError(e, s);
      }
    });
    return completer.future;
  }

  // ------------------------------------------------------- telemetria

  void _onStatus(RobotStatusModel s) {
    final prev = _status;
    _status = s;
    if (prev == null || prev.state != s.state) {
      _log('•', 'Estado: ${s.state.code}');
    }
    _lastStale = false;
    _lastTelemetryRefresh = null;
    notifyListeners();
    _statusOut.add(s);
  }

  void _onSensors(RobotSensorModel s) {
    _sensors = s;
    _history.add(s);
    if (_history.length > historyCapacity) _history.removeAt(0);
    notifyListeners();
    _sensorOut.add(s);
  }

  void _onResponse(RobotResponse r) {
    _lastResponse = r;
    if (r.kind != ResponseKind.config) _log('←', r.raw);
    notifyListeners();
  }

  void _checkStale() {
    if (_disposed) return;
    final stale = isStale;
    if (stale != _lastStale) {
      _lastStale = stale;
      if (stale && isReady) _log('!', 'Telemetria desatualizada (>1,5 s)');
      notifyListeners();
    }
    if (stale && isReady) unawaited(_refreshStaleTelemetry());
  }

  Future<void> _refreshStaleTelemetry() async {
    try {
      await refreshTelemetry();
    } catch (_) {
      // O banner e o botão de reconexão continuam disponíveis se falhar.
    }
  }

  void _startRssi() {
    _rssiTimer?.cancel();
    _rssiTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_disposed || _rssiReadInFlight || !isReady) return;
      _rssiReadInFlight = true;
      try {
        final value = await _ble.readRssi();
        if (!_disposed && isReady && value != null && value != _rssi) {
          _rssi = value;
          notifyListeners();
        }
      } catch (_) {
        // Falha ao ler RSSI não pode interromper a atualização da telemetria.
      } finally {
        _rssiReadInFlight = false;
      }
    });
  }

  void _stopRssi() {
    _rssiTimer?.cancel();
    _rssiTimer = null;
  }

  void _resetTelemetry() {
    _status = null;
    _sensors = null;
    _rssi = null;
    _lastResponse = null;
    _history.clear();
    lastDrive = null;
    _telemetryRefresh = null;
    _lastTelemetryRefresh = null;
  }

  void _setPhase(LinkPhase p) {
    _phase = p;
    notifyListeners();
  }

  void _log(String direction, String text) {
    _logs.add(LogLine(DateTime.now(), direction, text));
    if (_logs.length > 80) _logs.removeAt(0);
  }

  @override
  void dispose() {
    _disposed = true;
    _staleTimer?.cancel();
    _stopRssi();
    for (final s in _subs) {
      s.cancel();
    }
    _readyController.close();
    _stopController.close();
    _linkLostController.close();
    _statusOut.close();
    _sensorOut.close();
    super.dispose();
  }
}
