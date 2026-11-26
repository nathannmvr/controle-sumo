import 'package:flutter/material.dart';

import '../../state/robot_controller.dart';
import '../app_scope.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/led_indicator.dart';
import '../widgets/sensor_widgets.dart';

/// Tela 5: dashboard de telemetria e sensores.
class TelemetryScreen extends StatelessWidget {
  const TelemetryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final robot = scope.robot;
    final recorder = scope.recorder;
    return ListenableBuilder(
      listenable: Listenable.merge([robot, scope.config, recorder]),
      builder: (context, _) {
        final sensors = robot.sensors;
        final status = robot.status;
        final range = scope.config.rangeCm;
        final led = ledFor(robot);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(children: [
              LedIndicator(spec: led, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${status?.state.code ?? '—'}  •  ${led.label}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: Icon(
                  recorder.recording ? Icons.fiber_manual_record : Icons.radio_button_unchecked,
                  color: recorder.recording ? SumoColors.ledRed : null,
                ),
                title: Text(recorder.recording
                    ? 'Gravando (${recorder.manualSession ? 'manual' : 'automática'}) — ${recorder.sampleCount} amostras'
                    : 'Sem gravação ativa'),
                subtitle: Text(recorder.recording && recorder.startedAt != null
                    ? 'Desde ${fmtTime(recorder.startedAt!)}'
                    : 'Lutas são gravadas automaticamente do START ao STOP (Preferências).'),
                trailing: FilledButton.tonal(
                  onPressed: recorder.recording
                      ? (recorder.manualSession ? () => recorder.stopManual() : null)
                      : (robot.isReady ? () => recorder.startManual() : null),
                  child: Text(recorder.recording ? 'Encerrar' : 'Gravar'),
                ),
              ),
            ),
            const SectionTitle('Sensores Sharp (distância)'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  SharpPanel(sensors: sensors, rangeCm: range),
                  const SizedBox(height: 8),
                  Text(
                    'RANGE atual: ${range.toStringAsFixed(0)} cm  •  999 = sem alvo  •  '
                    'atualização a cada ~0,5 s'
                    '${sensors == null ? '' : '  •  recebido ${fmtTime(sensors.timestamp, millis: true)}'}',
                    style: const TextStyle(fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                ]),
              ),
            ),
            const SectionTitle('Histórico (últimos ~30 s)'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SharpHistoryChart(
                  history: robot.sensorHistory,
                  rangeCm: range,
                  capacity: RobotController.historyCapacity,
                ),
              ),
            ),
            const SectionTitle('Visualização de borda (TCRT5000)'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  EdgeChassis(borders: sensors?.borders ?? status?.borders),
                  const SizedBox(height: 10),
                  const Text('Legenda: [OK] preto (dojo)  •  [LIN] linha branca',
                      style: TextStyle(fontSize: 13)),
                ]),
              ),
            ),
          ],
        );
      },
    );
  }
}
