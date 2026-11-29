import 'package:flutter/material.dart';

import '../../data/app_settings.dart';
import '../../state/robot_controller.dart';
import '../app_scope.dart';
import '../format.dart';
import '../theme.dart';

void showMessage(BuildContext context, String message, {bool error = false, bool success = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    content: Text(message,
        style: TextStyle(fontSize: 16, color: error || success ? Colors.white : null)),
    backgroundColor: error
        ? Colors.red.shade900
        : success
            ? Colors.green.shade800
            : null,
    duration: Duration(seconds: error ? 5 : 2),
    behavior: SnackBarBehavior.floating,
  ));
}

void showOutcome(BuildContext context, CommandOutcome o) => showMessage(
      context,
      o.message,
      error: !o.success,
      success: o.success && o.statusConfirmed,
    );

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirmar',
  bool danger = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: danger
          ? const Icon(Icons.warning_amber_rounded, size: 40, color: SumoColors.warning)
          : null,
      title: Text(title),
      content: Text(message, style: const TextStyle(fontSize: 16)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: SumoColors.stop, foregroundColor: SumoColors.onStop)
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Botão de parada remota. Não é um E-Stop físico: depende do link BLE.
class RemoteStopButton extends StatelessWidget {
  const RemoteStopButton({super.key, this.compact = false});

  final bool compact;

  Future<void> _stop(BuildContext context) async {
    final o = await AppScope.of(context).robot.stop();
    if (context.mounted) showOutcome(context, o);
  }

  @override
  Widget build(BuildContext context) {
    final robot = AppScope.of(context).robot;
    return ListenableBuilder(
      listenable: robot,
      builder: (context, _) {
        final enabled = robot.isReady;
        final style = FilledButton.styleFrom(
          backgroundColor: SumoColors.stop,
          foregroundColor: SumoColors.onStop,
          disabledBackgroundColor: SumoColors.stop.withValues(alpha: 0.3),
          disabledForegroundColor: Colors.white70,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(compact ? 10 : 20)),
        );
        if (compact) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: FilledButton.icon(
              style: style.copyWith(
                  minimumSize: const WidgetStatePropertyAll(Size(48, 40))),
              onPressed: enabled ? () => _stop(context) : null,
              icon: const Icon(Icons.stop_circle),
              label: const Text('PARAR'),
            ),
          );
        }
        return SizedBox(
          width: double.infinity,
          height: 128,
          child: FilledButton(
            style: style,
            onPressed: enabled ? () => _stop(context) : null,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('PARAR',
                    style: TextStyle(fontFamily: VulkarisFonts.display, fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: 6)),
                Text(
                  robot.isBusy('STOP')
                      ? 'enviando STOP…'
                      : 'parada remota via BLE (não é E-Stop físico)',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Indicação aproximada de RSSI (diagnóstico, nunca garantia de segurança).
class RssiIndicator extends StatelessWidget {
  const RssiIndicator({super.key, required this.rssi, required this.settings, this.dense = false});

  final int? rssi;
  final AppSettings settings;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final value = rssi;
    final IconData icon;
    final Color color;
    if (value == null) {
      icon = Icons.signal_cellular_off;
      color = Colors.grey;
    } else if (value >= settings.rssiGood) {
      icon = Icons.signal_cellular_alt;
      color = SumoColors.ledGreen;
    } else if (value >= settings.rssiWeak) {
      icon = Icons.signal_cellular_alt_2_bar;
      color = SumoColors.warning;
    } else {
      icon = Icons.signal_cellular_alt_1_bar;
      color = SumoColors.ledRed;
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: dense ? 18 : 22),
        const SizedBox(width: 4),
        Text(value == null ? '— dBm' : '$value dBm',
            style: TextStyle(fontSize: dense ? 13 : 15, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

/// Faixa de alerta para link perdido ou telemetria desatualizada.
class ConnectionBanner extends StatelessWidget {
  const ConnectionBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final robot = AppScope.of(context).robot;
    return ListenableBuilder(
      listenable: robot,
      builder: (context, _) {
        if (robot.isConnecting) {
          return _banner(context, SumoColors.warning, Icons.bluetooth_searching,
              '${robot.phase.label} Confirme o PIN do Monitor Serial se o sistema pedir.');
        }
        if (!robot.isReady) {
          return _banner(
            context,
            SumoColors.stop,
            Icons.bluetooth_disabled,
            'Link BLE perdido. Comandos do app indisponíveis.',
            action: robot.canReconnect
                ? TextButton(
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    onPressed: () async {
                      final ok = await robot.reconnect();
                      if (!ok && context.mounted) {
                        showMessage(context, robot.errorMessage ?? 'Falha ao reconectar.', error: true);
                      }
                    },
                    child: const Text('RECONECTAR'),
                  )
                : null,
          );
        }
        if (robot.isStale) {
          final last = robot.status?.timestamp;
          return _banner(
            context,
            SumoColors.warning,
            Icons.timer_off,
            'Telemetria desatualizada (> 1,5 s sem status)'
            '${last == null ? '' : ' — último às ${fmtTime(last)}'}',
            action: Wrap(
              alignment: WrapAlignment.end,
              spacing: 4,
              children: [
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: robot.isRefreshingTelemetry
                      ? null
                      : () async {
                          final outcome =
                              await robot.refreshTelemetry(force: true);
                          if (context.mounted && outcome != null) {
                            showOutcome(context, outcome);
                          }
                        },
                  child: Text(robot.isRefreshingTelemetry
                      ? 'ATUALIZANDO…'
                      : 'STATUS'),
                ),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: robot.isConnecting
                      ? null
                      : () async {
                          final ok = await robot.reconnect();
                          if (!ok && context.mounted) {
                            showMessage(
                              context,
                              robot.errorMessage ?? 'Falha ao reconectar.',
                              error: true,
                            );
                          }
                        },
                  child: const Text('RECONECTAR'),
                ),
              ],
            ),
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  Widget _banner(BuildContext context, Color color, IconData icon, String text, {Widget? action}) {
    final fg = onColor(color);
    return Material(
      color: color,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(icon, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 15)),
            ),
            if (action != null) action,
          ],
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(text.toUpperCase(),
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(
                    fontFamily: VulkarisFonts.forText(text),
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2)),
      );
}

/// Preferências: limites de RSSI e gravação automática.
Future<void> showPreferencesSheet(BuildContext context) {
  final settings = AppScope.of(context).settings;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => ListenableBuilder(
      listenable: settings,
      builder: (ctx, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Preferências', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              Text('Sinal bom a partir de ${settings.rssiGood} dBm'),
              Slider(
                min: -90,
                max: -40,
                divisions: 50,
                value: settings.rssiGood.toDouble(),
                label: '${settings.rssiGood} dBm',
                onChanged: (v) => settings.update(good: v.round()),
              ),
              Text('Sinal fraco abaixo de ${settings.rssiWeak} dBm'),
              Slider(
                min: -100,
                max: -45,
                divisions: 55,
                value: settings.rssiWeak.toDouble().clamp(-100.0, -45.0),
                label: '${settings.rssiWeak} dBm',
                onChanged: (v) => settings.update(weak: v.round()),
              ),
              const Text(
                'O RSSI é só uma indicação aproximada do link; não é mecanismo de segurança.',
                style: TextStyle(fontSize: 13),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Gravar lutas automaticamente'),
                subtitle: const Text('Do START até o robô voltar a STOP/FAULT.'),
                value: settings.autoRecord,
                onChanged: (v) => settings.update(autoRecord: v),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
