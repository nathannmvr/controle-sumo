import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/ble_constants.dart';
import '../core/protocol.dart';
import 'robot_controller.dart';

enum DriveArrow { forward, backward, left, right }

/// Controle manual por setas.
///
/// Enquanto a tela de controle manual está aberta ([attach]), o app está em
/// primeiro plano e o Status é `MANUAL`, envia `DRIVE` a cada 100 ms, com as
/// setas pressionadas ou `DRIVE,0,0` (parado). Esse envio contínuo é o que
/// mantém o firmware em MANUAL: sem comandos por 350 ms ele volta a STOP.
/// Ao sair da tela, minimizar o app, perder o link ou tocar PARAR, os envios
/// param e o dead-man do firmware leva o robô a STOP.
class ManualDriveController extends ChangeNotifier with WidgetsBindingObserver {
  ManualDriveController(this.robot) {
    robot.addListener(_evaluate);
    _stopSub = robot.stopRequests.listen((_) => releaseAll());
    WidgetsBinding.instance.addObserver(this);
  }

  final RobotController robot;
  late final StreamSubscription<void> _stopSub;

  final Set<DriveArrow> _pressed = {};
  bool _attached = false;
  bool _foreground = true;
  Timer? _timer;
  int packetsSent = 0;

  bool isPressed(DriveArrow a) => _pressed.contains(a);

  /// Acelerador T: frente +100, trás −100.
  int get throttle =>
      (_pressed.contains(DriveArrow.forward) ? 100 : 0) -
      (_pressed.contains(DriveArrow.backward) ? 100 : 0);

  /// Direção G: direita +100, esquerda −100.
  int get steering =>
      (_pressed.contains(DriveArrow.right) ? 100 : 0) -
      (_pressed.contains(DriveArrow.left) ? 100 : 0);


  /// Diagonais com frente/tras e esquerda/direita pivotam conforme a seta lateral.
  (int, int) get output {
    final t = throttle;
    final g = steering;
    if (t != 0 && g < 0) return (-100, 100);
    if (t != 0 && g > 0) return (100, -100);
    return mixDrive(t, g);
  }

  /// Status MANUAL recente e link pronto.
  bool get canDrive =>
      robot.canOperate && robot.status?.state == RobotState.manual;

  /// Enviando `DRIVE` neste momento.
  bool get sending => _timer != null;

  String? get blockedReason {
    if (!robot.isReady) return 'Robô desconectado.';
    if (robot.isStale) return 'Telemetria desatualizada.';
    final s = robot.status;
    if (s == null) return 'Aguardando status do robô.';
    if (s.state == RobotState.counting) {
      return s.mode == OperationMode.manual
          ? 'Iniciando controle manual…'
          : 'Contagem de 3 s…';
    }
    if (s.state == RobotState.fault) {
      return 'FALHA (borda detectada no manual). Toque PARAR para limpar.';
    }
    if (s.state != RobotState.manual) {
      return s.mode == OperationMode.manual
          ? 'Modo MANUAL selecionado. Toque INICIAR.'
          : 'Selecione o modo MANUAL e toque INICIAR.';
    }
    return null;
  }

  /// A tela de controle manual abriu: pode manter o robô em MANUAL.
  void attach() {
    _attached = true;
    _evaluate();
  }

  /// A tela fechou: para de enviar (o firmware volta a STOP em 350 ms).
  void detach() {
    _attached = false;
    _pressed.clear();
    // Chamado no dispose da tela: não notifica durante a desmontagem.
    _stopTimer(sendNeutral: true, notify: false);
  }

  void setArrow(DriveArrow arrow, bool pressed) {
    final changed = pressed ? _pressed.add(arrow) : _pressed.remove(arrow);
    if (!changed) return;
    if (_timer != null) _tick(); // aplica a mudança sem esperar o próximo ciclo
    notifyListeners();
  }

  void releaseAll() {
    if (_pressed.isEmpty) return;
    _pressed.clear();
    if (_timer != null) _tick();
    notifyListeners();
  }

  void _evaluate() {
    final shouldSend = _attached && _foreground && canDrive;
    if (shouldSend && _timer == null) {
      packetsSent = 0;
      _tick(); // logo ao entrar em MANUAL, antes do dead-man de 350 ms
      _timer = Timer.periodic(BleConstants.driveInterval, (_) => _tick());
      notifyListeners();
    } else if (!shouldSend && _timer != null) {
      _pressed.clear();
      _stopTimer(sendNeutral: false);
    }
  }

  void _tick() {
    final (left, right) = output;
    robot.sendDrive(left, right);
    packetsSent++;
  }

  void _stopTimer({required bool sendNeutral, bool notify = true}) {
    final wasSending = _timer != null;
    _timer?.cancel();
    _timer = null;
    if (wasSending && sendNeutral && canDrive) robot.sendDrive(0, 0, force: true);
    if (wasSending && notify) notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // App em segundo plano ou sem foco: parar de enviar comandos.
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _pressed.clear();
      _stopTimer(sendNeutral: true);
    } else {
      _evaluate();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _stopSub.cancel();
    robot.removeListener(_evaluate);
    super.dispose();
  }
}
