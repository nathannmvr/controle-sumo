import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/ble_constants.dart';
import '../core/protocol.dart';
import '../core/session_models.dart';
import '../data/app_settings.dart';
import '../data/session_store.dart';
import 'config_controller.dart';
import 'robot_controller.dart';

/// Registro pós-combate: grava cada notificação de Status/Sensores com o
/// horário de recepção no celular (`received_at`).
///
/// Sessões automáticas começam quando o robô sai de STOP (SEARCH no AUTO ou
/// MANUAL imediato) e terminam ao voltar a STOP/FAULT ou ao perder o link.
class SessionRecorder extends ChangeNotifier {
  SessionRecorder({
    required this.robot,
    required this.config,
    required this.store,
    required this.settings,
  }) {
    _subs.add(robot.statusEvents.listen(_onStatus));
    _subs.add(robot.sensorEvents.listen(_onSensors));
    _subs.add(robot.linkLostEvents.listen((_) => _onLinkLost()));
  }

  final RobotController robot;
  final ConfigController config;
  final SessionStore store;
  final AppSettings settings;
  final List<StreamSubscription<Object?>> _subs = [];

  bool _recording = false;
  bool _manualSession = false;
  Future<int>? _sessionId;
  DateTime? startedAt;
  int sampleCount = 0;
  final List<SampleRow> _samples = [];
  final List<EventRow> _events = [];
  Timer? _flushTimer;

  RobotStatusModel? _lastStatus;
  RobotSensorModel? _lastSensors;

  /// Incrementa a cada sessão encerrada (para atualizar listas).
  int revision = 0;

  bool get recording => _recording;
  bool get manualSession => _manualSession;

  void startManual() => _start(manual: true);

  Future<void> stopManual() => _end('Encerrada pelo operador');

  void _start({required bool manual}) {
    if (_recording) return;
    _recording = true;
    _manualSession = manual;
    startedAt = DateTime.now();
    sampleCount = 0;
    _samples.clear();
    _events.clear();
    _sessionId = store.createSession(
      startedAt: startedAt!,
      origin: manual ? 'manual' : 'auto',
      device: robot.deviceName,
      configJson: jsonEncode(config.snapshot),
    );
    _flushTimer =
        Timer.periodic(const Duration(seconds: 2), (_) => _flush());
    // Sessão automática: o próprio _onStatus grava a amostra que a iniciou.
    if (manual && _lastStatus != null) _record('status');
    notifyListeners();
  }

  Future<void> _end(String reason) async {
    if (!_recording) return;
    _recording = false;
    _flushTimer?.cancel();
    _flushTimer = null;
    final idFuture = _sessionId;
    _sessionId = null;
    final samples = List.of(_samples);
    final events = List.of(_events);
    _samples.clear();
    _events.clear();
    notifyListeners();
    if (idFuture == null) return;
    try {
      final id = await idFuture;
      await store.insertSamples(id, samples);
      await store.insertEvents(id, events);
      await store.finishSession(id, endedAt: DateTime.now(), reason: reason);
    } catch (e) {
      debugPrint('Falha ao gravar sessão: $e');
    }
    revision++;
    notifyListeners();
  }

  Future<void> _flush() async {
    final idFuture = _sessionId;
    if (idFuture == null) return;
    if (_samples.isEmpty && _events.isEmpty) return;
    final samples = List.of(_samples);
    final events = List.of(_events);
    _samples.clear();
    _events.clear();
    try {
      final id = await idFuture;
      await store.insertSamples(id, samples);
      await store.insertEvents(id, events);
    } catch (e) {
      debugPrint('Falha ao gravar amostras: $e');
    }
  }

  void _onStatus(RobotStatusModel s) {
    final prev = _lastStatus;
    _lastStatus = s;
    final wasActive = prev?.state.isActive ?? false;

    if (!_recording && settings.autoRecord && s.state.isActive && !wasActive) {
      _start(manual: false);
    }
    if (!_recording) return;

    if (prev != null && prev.state != s.state) {
      _events.add(EventRow(
          receivedAt: s.timestamp,
          kind: 'state',
          detail: '${prev.state.code}->${s.state.code}'));
    }
    _record('status');

    if (!_manualSession &&
        wasActive &&
        (s.state == RobotState.stopped || s.state == RobotState.fault)) {
      _end(s.state == RobotState.fault ? 'FAULT' : 'STOP');
    }
  }

  void _onSensors(RobotSensorModel s) {
    _lastSensors = s;
    if (_recording) _record('sensor');
  }

  void _onLinkLost() {
    _lastStatus = null;
    if (!_recording) return;
    _events.add(EventRow(receivedAt: DateTime.now(), kind: 'disconnect'));
    _end('Desconexão BLE');
  }

  void _record(String source) {
    final st = _lastStatus;
    final se = _lastSensors;
    final fresh = se != null &&
        st != null &&
        st.timestamp.difference(se.timestamp).abs() <
            BleConstants.statusStaleAfter;
    _samples.add(SampleRow(
      receivedAt: source == 'sensor' ? se!.timestamp : st!.timestamp,
      source: source,
      state: st?.state.code,
      mode: st?.mode.code,
      strategy: st?.strategy.code,
      distanceLeft: (source == 'sensor' || fresh) ? se?.distanceLeftCm : null,
      distanceCenter:
          (source == 'sensor' || fresh) ? se?.distanceCenterCm : null,
      distanceRight: (source == 'sensor' || fresh) ? se?.distanceRightCm : null,
      edges: source == 'sensor' ? se?.borderBits : st?.borderBits,
      rssi: robot.rssi,
    ));
    sampleCount++;
    // Atualiza a UI no máximo a cada 4 amostras.
    if (sampleCount % 4 == 0) notifyListeners();
  }

  @override
  void dispose() {
    _flushTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
