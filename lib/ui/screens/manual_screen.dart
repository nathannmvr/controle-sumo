import 'package:flutter/material.dart';

import '../../core/ble_constants.dart';
import '../../state/manual_drive_controller.dart';
import '../../state/robot_controller.dart';
import '../app_scope.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/joystick.dart';

/// Tela 3: controle manual com dead-man.
class ManualScreen extends StatefulWidget {
  const ManualScreen({super.key});

  @override
  State<ManualScreen> createState() => _ManualScreenState();
}

class _ManualScreenState extends State<ManualScreen> {
  late ManualDriveController _manual;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _manual = AppScope.of(context).manual;
  }

  @override
  void dispose() {
    // Sair da tela = parar de enviar DRIVE (sem notificar durante o unmount).
    _manual.release(notify: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final robot = scope.robot;
    final manual = scope.manual;
    return ListenableBuilder(
      listenable: Listenable.merge([robot, manual, scope.config]),
      builder: (context, _) {
        final (left, right) = manual.output;
        final limit = scope.config.value('MANUAL') ?? '35';
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Estado: ${robot.status?.state.code ?? '—'}',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  Text('T ${manual.throttle}  G ${manual.steering}',
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 15)),
                  Text('DRIVE,$left,$right',
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 15, fontWeight: FontWeight.w800)),
                  Text('Limite firmware: $limit%', style: const TextStyle(fontSize: 13)),
                ],
              ),
              if (!manual.canDrive) ...[
                const SizedBox(height: 8),
                _ManualGate(robot: robot, reason: manual.blockedReason),
              ],
              const SizedBox(height: 8),
              Expanded(
                child: LayoutBuilder(builder: (context, c) {
                  final joystick = Joystick(
                    enabled: manual.canDrive,
                    onChanged: (v) => manual.setAxes(throttle: v.dy, steering: v.dx),
                  );
                  final deadman = _DeadmanButton(manual: manual);
                  if (c.maxWidth > c.maxHeight) {
                    return Row(children: [
                      Expanded(child: deadman),
                      const SizedBox(width: 16),
                      Expanded(child: joystick),
                    ]);
                  }
                  return Column(children: [
                    Expanded(child: joystick),
                    const SizedBox(height: 12),
                    SizedBox(height: 120, child: deadman),
                  ]);
                }),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ManualGate extends StatelessWidget {
  const _ManualGate({required this.robot, required this.reason});

  final RobotController robot;
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final s = robot.status;
    final inManualMode = s?.mode == OperationMode.manual;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(reason ?? 'Controle indisponível.',
                style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Text(
              'Com o robô em STOP: selecione MANUAL e toque INICIAR. Após a contagem '
              'de 3 s o status muda para MANUAL e o controle é liberado. Soltar o botão '
              'de habilitação faz o firmware voltar a STOP em 350 ms. Qualquer borda '
              'detectada no manual gera FAULT (use PARAR para limpar).',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: robot.isStopped && !inManualMode && !robot.isBusy('MODE')
                      ? () async {
                          final o = await robot.setMode(OperationMode.manual);
                          if (context.mounted) showOutcome(context, o);
                        }
                      : null,
                  child: const Text('Selecionar MANUAL'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: robot.isStopped && inManualMode && !robot.isBusy('START')
                      ? () async {
                          final o = await robot.start();
                          if (context.mounted) showOutcome(context, o);
                        }
                      : null,
                  child: const Text('INICIAR'),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

class _DeadmanButton extends StatelessWidget {
  const _DeadmanButton({required this.manual});

  final ManualDriveController manual;

  @override
  Widget build(BuildContext context) {
    final held = manual.deadmanHeld;
    final enabled = manual.canDrive;
    final scheme = Theme.of(context).colorScheme;
    final bg = held
        ? SumoColors.ledCyan
        : enabled
            ? scheme.primaryContainer
            : scheme.surfaceContainerHighest;
    final fg = onColor(bg);
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => manual.press(),
      onPointerUp: (_) => manual.release(),
      onPointerCancel: (_) => manual.release(),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: held ? Colors.black : scheme.outline, width: held ? 4 : 2),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(held ? Icons.pan_tool : Icons.touch_app, size: 36, color: fg),
            const SizedBox(height: 4),
            Text(
              held ? 'DIRIGINDO — solte para parar' : 'SEGURE PARA DIRIGIR',
              textAlign: TextAlign.center,
              style: TextStyle(color: fg, fontSize: 20, fontWeight: FontWeight.w900),
            ),
            Text(
              held
                  ? 'DRIVE a cada ${BleConstants.driveInterval.inMilliseconds} ms • ${manual.packetsSent} pacotes'
                  : 'dead-man: sem comandos por ${BleConstants.firmwareDeadman.inMilliseconds} ms o robô para',
              textAlign: TextAlign.center,
              style: TextStyle(color: fg, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
