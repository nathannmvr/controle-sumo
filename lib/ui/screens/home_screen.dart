import 'package:flutter/material.dart';

import '../../state/robot_controller.dart';
import '../app_scope.dart';
import '../theme.dart';
import '../widgets/brand.dart';
import '../widgets/common.dart';
import '../widgets/led_indicator.dart';
import 'cockpit_screen.dart';
import 'config_screen.dart';
import 'manual_screen.dart';
import 'sessions_screen.dart';
import 'telemetry_screen.dart';

/// Navegação principal com o robô conectado.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  Future<void> _leave() async {
    final robot = AppScope.of(context).robot;
    final leave = !robot.isReady ||
        await confirmDialog(
          context,
          title: 'Desconectar do robô?',
          message:
              'O app deixará de enviar comandos. Com BLEFS=1 o robô autônomo para ao '
              'perder o link; com BLEFS=0 ele continua. Envie PARAR antes, se necessário.',
          confirmLabel: 'Desconectar',
        );
    if (!leave || !mounted) return;
    await robot.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  Widget _body() => switch (_tab) {
        0 => const CockpitScreen(),
        2 => const TelemetryScreen(),
        3 => const ConfigScreen(),
        // 1 (Manual) abre em tela cheia; ver onDestinationSelected.
        _ => const SessionsScreen(),
      };

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final robot = scope.robot;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          leading: ListenableBuilder(
            listenable: robot,
            builder: (context, _) => Center(child: LedIndicator(spec: ledFor(robot), size: 24)),
          ),
          title: ListenableBuilder(
            listenable: Listenable.merge([robot, scope.settings]),
            builder: (context, _) => Row(children: [
              const VulkarisLogo(size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(robot.deviceName,
                          style: TextStyle(
                              fontFamily: VulkarisFonts.forText(robot.deviceName),
                              fontWeight: FontWeight.w900,
                              fontSize: 17,
                              letterSpacing: 1)),
                    ),
                    Row(children: [
                      Text(robot.phase.label,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 10),
                      RssiIndicator(rssi: robot.rssi, settings: scope.settings, dense: true),
                    ]),
                  ],
                ),
              ),
            ]),
          ),
          actions: [
            if (_tab != 0) const RemoteStopButton(compact: true),
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'status':
                    final o = await robot.requestStatus();
                    if (context.mounted) showOutcome(context, o);
                  case 'reconnect':
                    final ok = await robot.reconnect();
                    if (!ok && context.mounted) {
                      showMessage(context, robot.errorMessage ?? 'Falha ao reconectar.', error: true);
                    }
                  case 'linkloss':
                    robot.simulateLinkLoss();
                  case 'prefs':
                    await showPreferencesSheet(context);
                  case 'disconnect':
                    await _leave();
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'status', child: Text('Forçar leitura (STATUS)')),
                if (robot.canReconnect)
                  const PopupMenuItem(value: 'reconnect', child: Text('Reconectar')),
                if (robot.isDemo && robot.isReady)
                  const PopupMenuItem(
                      value: 'linkloss', child: Text('Simular queda do link (demo)')),
                const PopupMenuItem(value: 'prefs', child: Text('Preferências')),
                const PopupMenuItem(value: 'disconnect', child: Text('Desconectar')),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            if (robot.isDemo)
              const Material(
                color: Color(0xFF6A1B9A),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(children: [
                    Icon(Icons.science, color: Colors.white),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'MODO DEMONSTRAÇÃO — robô simulado, nenhum robô real conectado',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ]),
                ),
              ),
            const ConnectionBanner(),
            Expanded(child: _body()),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) {
            if (i == 1) {
              openManualControl(context);
            } else {
              setState(() => _tab = i);
            }
          },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.dashboard), label: 'Cockpit'),
            NavigationDestination(icon: Icon(Icons.sports_esports), label: 'Manual'),
            NavigationDestination(icon: Icon(Icons.sensors), label: 'Sensores'),
            NavigationDestination(icon: Icon(Icons.tune), label: 'Config'),
            NavigationDestination(icon: Icon(Icons.history), label: 'Lutas'),
          ],
        ),
      ),
    );
  }
}
