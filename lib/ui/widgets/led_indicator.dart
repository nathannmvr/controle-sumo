import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/ble_constants.dart';
import '../../state/robot_controller.dart';
import '../theme.dart';

/// Espelho do LED RGB físico (seção 1.7.3 da especificação).
class LedSpec {
  const LedSpec(this.color, this.label, {this.blink});

  final Color color;
  final String label;

  /// Meio período do pisca; `null` = contínuo.
  final Duration? blink;
}

LedSpec ledFor(RobotController robot) {
  if (!robot.isReady) {
    return const LedSpec(SumoColors.ledRed, 'Vermelho piscante lento: BLE desconectado',
        blink: Duration(milliseconds: 600));
  }
  final state = robot.status?.state;
  switch (state) {
    case RobotState.fault:
      return const LedSpec(SumoColors.ledRed, 'Vermelho piscante rápido: falha travada',
          blink: Duration(milliseconds: 120));
    case RobotState.stopped:
      return const LedSpec(SumoColors.ledBlue, 'Azul contínuo: conectado e parado');
    case RobotState.counting:
      return const LedSpec(
        SumoColors.ledYellow,
        'Amarelo piscante: contagem AUTO de 3 s',
        blink: Duration(milliseconds: 250),
      );
    case RobotState.searching:
    case RobotState.attacking:
      return const LedSpec(SumoColors.ledGreen, 'Verde contínuo: buscando/atacando');
    case RobotState.manual:
      return const LedSpec(SumoColors.ledCyan, 'Ciano contínuo: controle manual');
    case RobotState.evading:
      return const LedSpec(SumoColors.ledYellow, 'Amarelo contínuo: fugindo da borda');
    case RobotState.otaActive:
      return const LedSpec(SumoColors.ledMagenta, 'Magenta: atualização OTA');
    case RobotState.unknown:
    case null:
      return const LedSpec(SumoColors.ledOff, 'Aguardando status');
  }
}

class LedIndicator extends StatefulWidget {
  const LedIndicator({super.key, required this.spec, this.size = 22});

  final LedSpec spec;
  final double size;

  @override
  State<LedIndicator> createState() => _LedIndicatorState();
}

class _LedIndicatorState extends State<LedIndicator> {
  Timer? _timer;
  bool _on = true;

  @override
  void initState() {
    super.initState();
    _configure();
  }

  @override
  void didUpdateWidget(LedIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.blink != widget.spec.blink) _configure();
  }

  void _configure() {
    _timer?.cancel();
    _timer = null;
    _on = true;
    final blink = widget.spec.blink;
    if (blink != null) {
      _timer = Timer.periodic(blink, (_) {
        if (mounted) setState(() => _on = !_on);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = _on ? widget.spec.color : widget.spec.color.withValues(alpha: 0.12);
    return Tooltip(
      message: widget.spec.label,
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.black54, width: 2),
          boxShadow: _on
              ? [BoxShadow(color: widget.spec.color.withValues(alpha: 0.7), blurRadius: 10)]
              : null,
        ),
      ),
    );
  }
}
