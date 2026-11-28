import 'package:flutter/material.dart';

import '../../core/ble_constants.dart';
import '../../state/config_controller.dart';
import '../../state/robot_controller.dart';
import '../app_scope.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/led_indicator.dart';
import 'manual_screen.dart';

/// Tela 2: cockpit operacional (estado, modo, estratégia, STOP/START).
class CockpitScreen extends StatelessWidget {
  const CockpitScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final robot = scope.robot;
    final config = scope.config;
    return ListenableBuilder(
      listenable: Listenable.merge([robot, config]),
      builder: (context, _) {
        final s = robot.status;
        final canChange = robot.isStopped;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _StateCard(robot: robot),
            const SizedBox(height: 8),
            _SafetyChips(config: config),
            const SectionTitle('Modo de operação'),
            SegmentedButton<OperationMode>(
              segments: const [
                ButtonSegment(
                    value: OperationMode.automatic,
                    label: Text('AUTÔNOMO'),
                    icon: Icon(Icons.smart_toy)),
                ButtonSegment(
                    value: OperationMode.manual,
                    label: Text('MANUAL'),
                    icon: Icon(Icons.sports_esports)),
              ],
              selected: s == null ? <OperationMode>{} : {s.mode},
              emptySelectionAllowed: true,
              showSelectedIcon: false,
              onSelectionChanged: canChange && !robot.isBusy('MODE')
                  ? (set) async {
                      if (set.isEmpty) return;
                      final o = await robot.setMode(set.first);
                      if (context.mounted) showOutcome(context, o);
                    }
                  : null,
            ),
            const SectionTitle('Estratégia autônoma'),
            SegmentedButton<RobotStrategy>(
              segments: [
                for (final st in RobotStrategy.values)
                  ButtonSegment(
                    value: st,
                    label: Text('${st.code}\n${st.label}', textAlign: TextAlign.center),
                    tooltip: st.description,
                  ),
              ],
              selected: s == null ? <RobotStrategy>{} : {s.strategy},
              emptySelectionAllowed: true,
              showSelectedIcon: false,
              onSelectionChanged: canChange && !robot.isBusy('STRAT')
                  ? (set) async {
                      if (set.isEmpty) return;
                      final o = await robot.setStrategy(set.first);
                      if (context.mounted) showOutcome(context, o);
                    }
                  : null,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                canChange
                    ? 'Modo e estratégia só podem ser trocados com o robô parado.'
                    : '* Bloqueado: modo e estratégia só mudam com o robô em STOP.',
                style: const TextStyle(fontSize: 13),
              ),
            ),
            const SizedBox(height: 18),
            const RemoteStopButton(),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 84,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        foregroundColor: Theme.of(context).colorScheme.onPrimary,
                      ),
                      // No modo MANUAL o INICIAR abre o controle por setas: é
                      // ele que mantém o robô em MANUAL enviando DRIVE.
                      onPressed: s?.mode == OperationMode.manual
                          ? (robot.isReady ? () => openManualControl(context) : null)
                          : robot.isStopped && !robot.isBusy('START')
                              ? () async {
                                  final o = await robot.start();
                                  if (context.mounted) showOutcome(context, o);
                                }
                              : null,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          FittedBox(
                            child: Text(
                                s?.mode == OperationMode.manual ? 'CONTROLE' : 'INICIAR',
                                style: const TextStyle(
                                    fontFamily: VulkarisFonts.display,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900)),
                          ),
                          Text(
                              s?.mode == OperationMode.manual
                                  ? '(abrir setas)'
                                  : '(início imediato)',
                              style: const TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 84,
                    child: OutlinedButton(
                      onPressed: robot.isReady && !robot.isBusy('STATUS')
                          ? () async {
                              final o = await robot.requestStatus();
                              if (context.mounted) showOutcome(context, o);
                            }
                          : null,
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('STATUS', style: TextStyle(fontFamily: VulkarisFonts.display, fontSize: 20, fontWeight: FontWeight.w900)),
                          Text('(forçar leitura)', style: TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (config.flag('TEST') == true)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'TEST=1: motores bloqueados — o firmware recusará START (ERR,START,TEST).',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            const SectionTitle('Mensagens recentes'),
            _LogCard(robot: robot),
          ],
        );
      },
    );
  }
}

class _StateCard extends StatelessWidget {
  const _StateCard({required this.robot});

  final RobotController robot;

  @override
  Widget build(BuildContext context) {
    final s = robot.status;
    final led = ledFor(robot);
    final stale = robot.isReady && robot.isStale;
    final bg = stale ? Colors.grey.shade700 : led.color;
    final fg = onColor(bg);
    final title = !robot.isReady
        ? 'DESCONECTADO'
        : s == null
            ? 'AGUARDANDO STATUS'
            : '${s.state.label} (${s.state.code})';
    return Card(
      color: bg,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              LedIndicator(spec: led, size: 20),
              const SizedBox(width: 10),
              Text('ESTADO DO ROBÔ',
                  style: TextStyle(color: fg, fontWeight: FontWeight.w800, letterSpacing: 1)),
              const Spacer(),
              if (s != null)
                Text(fmtTime(s.timestamp), style: TextStyle(color: fg, fontSize: 12)),
            ]),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(title,
                  style: TextStyle(fontFamily: VulkarisFonts.forText(title), color: fg, fontSize: 28, fontWeight: FontWeight.w900)),
            ),
            if (stale)
              Text('TELEMETRIA DESATUALIZADA — estado pode ter mudado',
                  style: TextStyle(color: fg, fontWeight: FontWeight.w900)),
            if (s != null) ...[
              const SizedBox(height: 6),
              Text(
                'Modo: ${s.mode.label}   •   Estratégia: ${s.strategy.code} ${s.strategy.label}',
                style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w600),
              ),
              Text(
                'Bordas FE FD TE TD: ${s.borderBits.split('').join('  ')}'
                '${s.anyBorder ? '   ⚠ LINHA' : ''}',
                style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ],
            Text(led.label, style: TextStyle(color: fg, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _SafetyChips extends StatelessWidget {
  const _SafetyChips({required this.config});

  final ConfigController config;

  @override
  Widget build(BuildContext context) {
    final test = config.flag('TEST');
    final blefs = config.flag('BLEFS');
    final manual = config.value('MANUAL');
    Widget chip(String text, Color? color, IconData icon) => Chip(
          avatar: Icon(icon, size: 18, color: color == null ? null : onColor(color)),
          label: Text(text,
              style: TextStyle(
                  fontWeight: FontWeight.w800, color: color == null ? null : onColor(color))),
          backgroundColor: color,
        );
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        chip(
          test == null ? 'TEST ?' : (test ? 'TEST=1 motores bloqueados' : 'TEST=0 motores habilitados'),
          test == false ? SumoColors.warning : null,
          test == true ? Icons.lock : Icons.lock_open,
        ),
        chip(
          blefs == null ? 'BLEFS ?' : (blefs ? 'BLEFS=1 para ao desconectar' : 'BLEFS=0 continua sem link'),
          blefs == false ? SumoColors.warning : null,
          Icons.link_off,
        ),
        if (manual != null) chip('Manual ≤ $manual%', null, Icons.speed),
        if (config.loading) chip('Lendo config ${config.loadedCount}/${config.totalKeys}', null, Icons.sync),
      ],
    );
  }
}

class _LogCard extends StatelessWidget {
  const _LogCard({required this.robot});

  final RobotController robot;

  @override
  Widget build(BuildContext context) {
    final logs = robot.logs.reversed.take(10).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: logs.isEmpty
            ? const Text('Sem mensagens.')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final l in logs)
                    Text(
                      '${fmtTime(l.at, millis: true)}  ${l.direction}  ${l.text}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        color: l.direction == '!' ? SumoColors.ledRed : null,
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
