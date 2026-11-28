import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/ble_constants.dart';
import '../../state/manual_drive_controller.dart';
import '../../state/robot_controller.dart';
import '../app_scope.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/led_indicator.dart';

/// Abre o controle manual em tela cheia, na horizontal.
Future<void> openManualControl(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const ManualDriveScreen()));

/// Tela 3: controle manual por setas (celular na horizontal).
///
/// Esquerda: frente/trás. Direita: esquerda/direita. Segurar uma seta move o
/// robô; soltar envia velocidade zero.
class ManualDriveScreen extends StatefulWidget {
  const ManualDriveScreen({super.key});

  @override
  State<ManualDriveScreen> createState() => _ManualDriveScreenState();
}

class _ManualDriveScreenState extends State<ManualDriveScreen> {
  late ManualDriveController _manual;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _manual = AppScope.of(context).manual;
    _manual.attach();
  }

  @override
  void dispose() {
    // Sair da tela = parar de enviar DRIVE.
    _manual.detach();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final robot = scope.robot;
    final manual = scope.manual;
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([robot, manual, scope.config]),
          builder: (context, _) {
            final enabled = manual.canDrive;
            Widget arrow(DriveArrow a, IconData icon, String label) => _ArrowButton(
                  icon: icon,
                  label: label,
                  enabled: enabled,
                  pressed: manual.isPressed(a),
                  onChanged: (p) => manual.setArrow(a, p),
                );
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Esquerda: frente e trás.
                  Expanded(
                    flex: 3,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(child: arrow(DriveArrow.forward, Icons.keyboard_arrow_up_rounded, 'FRENTE')),
                      const SizedBox(height: 12),
                      Expanded(child: arrow(DriveArrow.backward, Icons.keyboard_arrow_down_rounded, 'TRÁS')),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Expanded(flex: 4, child: _CenterPanel(robot: robot, manual: manual)),
                  const SizedBox(width: 12),
                  // Direita: esquerda e direita.
                  Expanded(
                    flex: 3,
                    child: Row(children: [
                      Expanded(child: arrow(DriveArrow.left, Icons.keyboard_arrow_left_rounded, 'ESQ.')),
                      const SizedBox(width: 12),
                      Expanded(child: arrow(DriveArrow.right, Icons.keyboard_arrow_right_rounded, 'DIR.')),
                    ]),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CenterPanel extends StatelessWidget {
  const _CenterPanel({required this.robot, required this.manual});

  final RobotController robot;
  final ManualDriveController manual;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final config = AppScope.of(context).config;
    final s = robot.status;
    final led = ledFor(robot);
    final (left, right) = manual.output;
    final reason = manual.blockedReason;
    final inManualMode = s?.mode == OperationMode.manual;
    final limit = config.value('MANUAL') ?? '100';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          IconButton(
            tooltip: 'Sair do controle manual',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back),
          ),
          LedIndicator(spec: led, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                s == null ? 'SEM STATUS' : s.state.label,
                style: TextStyle(
                  fontFamily: VulkarisFonts.forText(s?.state.label ?? ''),
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                ),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 4),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: scheme.outlineVariant, width: 1.5),
            ),
            child: reason == null
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('DRIVE,$left,$right',
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 22, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text(
                        'Limite do firmware: $limit%  •  ${manual.packetsSent} pacotes',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Segure as setas para mover. Sair desta tela para o robô em '
                        '${BleConstants.firmwareDeadman.inMilliseconds} ms.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(reason,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                            onPressed: robot.isStopped && !inManualMode && !robot.isBusy('MODE')
                                ? () async {
                                    final o = await robot.setMode(OperationMode.manual);
                                    if (context.mounted) showOutcome(context, o);
                                  }
                                : null,
                            child: const FittedBox(child: Text('MODO MANUAL')),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                            onPressed: robot.isStopped && inManualMode && !robot.isBusy('START')
                                ? () async {
                                    final o = await robot.start();
                                    if (context.mounted) showOutcome(context, o);
                                  }
                                : null,
                            child: const FittedBox(child: Text('INICIAR')),
                          ),
                        ),
                      ]),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 8),
        const SizedBox(height: 72, child: _StopButton()),
      ],
    );
  }
}

class _StopButton extends StatelessWidget {
  const _StopButton();

  @override
  Widget build(BuildContext context) {
    final robot = AppScope.of(context).robot;
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: SumoColors.stop,
        foregroundColor: SumoColors.onStop,
        disabledBackgroundColor: SumoColors.stop.withValues(alpha: 0.3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      onPressed: robot.isReady
          ? () async {
              final o = await robot.stop();
              if (context.mounted) showOutcome(context, o);
            }
          : null,
      child: const Text('PARAR',
          style: TextStyle(
              fontFamily: VulkarisFonts.display,
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: 4)),
    );
  }
}

/// Seta grande: pressionada enquanto o dedo estiver sobre ela.
class _ArrowButton extends StatefulWidget {
  const _ArrowButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.pressed,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final bool pressed;
  final ValueChanged<bool> onChanged;

  @override
  State<_ArrowButton> createState() => _ArrowButtonState();
}

class _ArrowButtonState extends State<_ArrowButton> {
  final Set<int> _pointers = {};

  void _down(PointerEvent e) {
    if (!widget.enabled) return;
    _pointers.add(e.pointer);
    if (_pointers.length == 1) widget.onChanged(true);
  }

  void _up(PointerEvent e) {
    if (!_pointers.remove(e.pointer)) return;
    if (_pointers.isEmpty) widget.onChanged(false);
  }

  @override
  void didUpdateWidget(_ArrowButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Se o controle foi desabilitado (STOP, link perdido), esquece os dedos.
    if (!widget.enabled) _pointers.clear();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = widget.pressed && widget.enabled;
    final bg = active
        ? scheme.primary
        : widget.enabled
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerLow;
    final fg = active
        ? scheme.onPrimary
        : widget.enabled
            ? scheme.primary
            : scheme.onSurface.withValues(alpha: 0.3);
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: active ? scheme.secondary : scheme.outlineVariant,
            width: active ? 4 : 2,
          ),
          boxShadow: active
              ? [BoxShadow(color: scheme.primary.withValues(alpha: 0.45), blurRadius: 18)]
              : null,
        ),
        child: LayoutBuilder(
          builder: (context, c) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(widget.icon, size: (c.biggest.shortestSide * 0.62).clamp(32.0, 140.0), color: fg),
              Text(widget.label,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w900, fontSize: 14)),
            ],
          ),
        ),
      ),
    );
  }
}
