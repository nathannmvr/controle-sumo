import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/ble_constants.dart';
import '../core/config_keys.dart';
import '../core/protocol.dart';
import 'robot_controller.dart';

/// Configuração remota: mostra só valores confirmados pelo firmware.
class ConfigController extends ChangeNotifier {
  ConfigController(this.robot) {
    _readySub = robot.readyEvents.listen((_) => loadAll());
    robot.addListener(_onRobotChanged);
  }

  final RobotController robot;
  late final StreamSubscription<void> _readySub;

  final Map<String, String> _values = {};
  final Map<String, String> _loadErrors = {};
  bool _loading = false;
  int _loadedCount = 0;
  String? _busyKey;
  DateTime? loadedAt;
  bool _wasStopped = false;

  bool get loading => _loading;
  int get loadedCount => _loadedCount;
  int get totalKeys => configKeys.length;
  String? get busyKey => _busyKey;

  /// Último valor confirmado pelo firmware (`CFG,...` ou `OK,CFG,...`).
  String? value(String key) => _values[key];
  String? loadError(String key) => _loadErrors[key];
  Map<String, String> get snapshot => Map.unmodifiable(_values);

  bool? flag(String key) => switch (_values[key]) {
        '1' => true,
        '0' => false,
        _ => null,
      };

  double? number(String key) {
    final v = _values[key];
    return v == null ? null : double.tryParse(v);
  }

  double get rangeCm => number('RANGE') ?? 95.0;

  bool get canEdit => robot.isStopped && !_loading && _busyKey == null;

  String? get lockReason {
    if (!robot.isReady) return 'Robô desconectado.';
    if (robot.isStale) return 'Telemetria desatualizada: aguardando status.';
    final state = robot.status?.state;
    if (state != RobotState.stopped) {
      return 'Ajustes só com o robô em STOP (estado atual: ${state?.code ?? '?'}).';
    }
    if (_loading) return 'Lendo configuração do robô…';
    return null;
  }

  /// Lê todas as chaves, uma por vez (a característica Resposta só guarda a
  /// última mensagem).
  Future<void> loadAll() async {
    if (_loading) return;
    _loading = true;
    _loadedCount = 0;
    _loadErrors.clear();
    notifyListeners();
    try {
      for (final spec in configKeys) {
        if (!robot.isReady) break;
        final outcome = await robot.getConfig(spec.key);
        final r = outcome.response;
        final v = r?.configValue;
        if (outcome.success && r != null && r.kind == ResponseKind.config && v != null) {
          _values[spec.key] = v;
          _loadErrors.remove(spec.key);
        } else {
          _loadErrors[spec.key] = outcome.message;
        }
        _loadedCount++;
        notifyListeners();
      }
      loadedAt = DateTime.now();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Valida localmente e envia `SET`. Só atualiza o valor exibido com a
  /// confirmação `OK,CFG,...` do firmware.
  Future<CommandOutcome> save(ConfigKeySpec spec, String input) async {
    final command = 'SET,${spec.key}';
    final invalid = spec.validate(input);
    if (invalid != null) return CommandOutcome.failure(command, invalid);
    final normalized = spec.normalize(input);

    final crossError = _crossValidate(spec.key, spec.parse(normalized)!);
    if (crossError != null) return CommandOutcome.failure(command, crossError);

    if (!canEdit) {
      return CommandOutcome.failure(
          command, lockReason ?? 'Ajuste indisponível no momento.');
    }

    _busyKey = spec.key;
    notifyListeners();
    try {
      final outcome = await robot.setConfig(spec.key, normalized);
      final confirmedValue = outcome.response?.configValue;
      if (outcome.success && confirmedValue != null) {
        _values[spec.key] = confirmedValue;
        _loadErrors.remove(spec.key);
        return CommandOutcome(
          command: outcome.command,
          success: true,
          response: outcome.response,
          message: '${spec.key} salvo: $confirmedValue${spec.unit.isEmpty ? '' : ' ${spec.unit}'}',
        );
      }
      return outcome;
    } finally {
      _busyKey = null;
      notifyListeners();
    }
  }

  String? _crossValidate(String key, num value) {
    if (key == 'RMIN') {
      final rmax = number('RMAX');
      if (rmax != null && value > rmax) {
        return 'RMIN deve ser ≤ RMAX (${formatConfigNumber(rmax)} ms). Aumente RMAX primeiro.';
      }
    }
    if (key == 'RMAX') {
      final rmin = number('RMIN');
      if (rmin != null && value < rmin) {
        return 'RMAX deve ser ≥ RMIN (${formatConfigNumber(rmin)} ms). Reduza RMIN primeiro.';
      }
    }
    return null;
  }

  Future<CommandOutcome> reset() async {
    if (!canEdit) {
      return CommandOutcome.failure(
          'RESETCFG', lockReason ?? 'Ajuste indisponível no momento.');
    }
    _busyKey = 'RESETCFG';
    notifyListeners();
    final outcome = await robot.resetConfig().whenComplete(() {
      _busyKey = null;
      notifyListeners();
    });
    if (outcome.success) await loadAll();
    return outcome;
  }

  void _onRobotChanged() {
    final stopped = robot.isStopped;
    if (stopped != _wasStopped) {
      _wasStopped = stopped;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _readySub.cancel();
    robot.removeListener(_onRobotChanged);
    super.dispose();
  }
}
