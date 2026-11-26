import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/ble_constants.dart';
import '../core/protocol.dart';
import 'robot_controller.dart';

/// Controle manual com dead-man: envia `DRIVE` a cada 100 ms somente
/// enquanto o botão de habilitação está pressionado e o Status é `MANUAL`.
///
/// O dead-man de 350 ms do firmware continua sendo a proteção independente.
class ManualDriveController extends ChangeNotifier with WidgetsBindingObserver {
  ManualDriveController(this.robot) {
    robot.addListener(_onRobotChanged);
    _stopSub = robot.stopRequests.listen((_) => release(sendNeutral: false));
    WidgetsBinding.instance.addObserver(this);
  }

  final RobotController robot;
  late final StreamSubscription<void> _stopSub;

  int _throttle = 0;
  int _steering = 0;
  bool _held = false;
  Timer? _timer;
  int packetsSent = 0;

  /// Acelerador T (−100..100, positivo = frente).
  int get throttle => _throttle;

  /// Direção G (−100..100, positivo = direita).
  int get steering => _steering;
  bool get deadmanHeld => _held;

  /// Velocidades enviadas: E = clamp(T + G), D = clamp(T − G).
  (int, int) get output => mixDrive(_throttle, _steering);

  bool get canDrive =>
      robot.canOperate && robot.status?.state == RobotState.manual;

  String? get blockedReason {
    if (!robot.isReady) return 'Robô desconectado.';
    if (robot.isStale) return 'Telemetria desatualizada.';
    if (robot.status?.state != RobotState.manual) {
      return 'Aguardando estado MANUAL no Status.';
    }
    return null;
  }

  /// [throttle] e [steering] normalizados em −1..1.
  void setAxes({required double throttle, required double steering}) {
    final t = (throttle * 100).round().clamp(-100, 100);
    final g = (steering * 100).round().clamp(-100, 100);
    if (t == _throttle && g == _steering) return;
    _throttle = t;
    _steering = g;
    notifyListeners();
  }

  void press() {
    if (_held || !canDrive) return;
    _held = true;
    packetsSent = 0;
    _tick();
    _timer = Timer.periodic(BleConstants.driveInterval, (_) => _tick());
    notifyListeners();
  }

  void _tick() {
    if (!canDrive) {
      release(sendNeutral: false);
      return;
    }
    final (left, right) = output;
    robot.sendDrive(left, right);
    packetsSent++;
  }

  /// Para de enviar `DRIVE`. Com [sendNeutral], envia um único `DRIVE,0,0`
  /// para neutralizar imediatamente; depois o dead-man do firmware leva o
  /// robô a STOP.
  void release({bool sendNeutral = true, bool notify = true}) {
    if (!_held && _timer == null) return;
    _timer?.cancel();
    _timer = null;
    _held = false;
    _throttle = 0;
    _steering = 0;
    if (sendNeutral && robot.isReady && robot.status?.state == RobotState.manual) {
      robot.sendDrive(0, 0, force: true);
    }
    if (notify) notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // App em segundo plano ou sem foco: parar de enviar comandos.
    if (state != AppLifecycleState.resumed) release();
  }

  void _onRobotChanged() {
    if (_held && !canDrive) release(sendNeutral: false);
  }

  @override
  void dispose() {
    release(sendNeutral: false, notify: false);
    WidgetsBinding.instance.removeObserver(this);
    _stopSub.cancel();
    robot.removeListener(_onRobotChanged);
    super.dispose();
  }
}
