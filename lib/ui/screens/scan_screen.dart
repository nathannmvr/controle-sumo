import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../core/ble_constants.dart';
import '../../data/sumo_ble_service.dart';
import '../../state/robot_controller.dart';
import '../app_scope.dart';
import '../theme.dart';
import '../widgets/app_update_card.dart';
import '../widgets/brand.dart';
import '../widgets/common.dart';
import 'home_screen.dart';
import 'sessions_screen.dart';

/// Tela 1: radar de conexão e pareamento.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  StreamSubscription<List<ScanResult>>? _resultsSub;
  StreamSubscription<bool>? _scanningSub;
  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  List<ScanResult> _results = [];
  bool _scanning = false;
  bool? _supported;
  BluetoothAdapterState _adapter = BluetoothAdapterState.unknown;
  String? _error;

  @override
  void initState() {
    super.initState();
    FlutterBluePlus.isSupported.then((v) {
      if (mounted) setState(() => _supported = v);
    });
    _adapterSub = FlutterBluePlus.adapterState.listen((s) {
      if (!mounted) return;
      final wasOn = _adapter == BluetoothAdapterState.on;
      setState(() => _adapter = s);
      if (s == BluetoothAdapterState.on && !wasOn) _startScan();
    });
    _resultsSub = FlutterBluePlus.scanResults.listen((list) {
      if (!mounted) return;
      final filtered = list.where(SumoBleService.isSumoCandidate).toList()
        ..sort((a, b) => b.rssi.compareTo(a.rssi));
      setState(() => _results = filtered);
    }, onError: (Object e) {
      if (mounted) setState(() => _error = 'Erro no escaneamento: $e');
    });
    _scanningSub = FlutterBluePlus.isScanning.listen((v) {
      if (mounted) setState(() => _scanning = v);
    });
  }

  @override
  void dispose() {
    _resultsSub?.cancel();
    _scanningSub?.cancel();
    _adapterSub?.cancel();
    FlutterBluePlus.stopScan();
    super.dispose();
  }

  Future<void> _startScan() async {
    if (_adapter != BluetoothAdapterState.on) return;
    setState(() {
      _error = null;
      _results = [];
    });
    try {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 12));
    } catch (e) {
      if (mounted) setState(() => _error = 'Falha ao escanear: ${describeError(e)}');
    }
  }

  /// [r] nulo = modo demonstração (robô simulado).
  Future<void> _connect(ScanResult? r) async {
    final robot = AppScope.of(context).robot;
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {
      // Sem Bluetooth: o modo demonstração funciona mesmo assim.
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ConnectDialog(
        device: r?.device,
        name: r == null ? 'Modo demonstração' : SumoBleService.displayName(r),
      ),
    );
    if (!mounted) return;
    if (ok == true) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const HomeScreen()),
      );
      if (mounted) _startScan();
    } else {
      showMessage(context, robot.errorMessage ?? 'Conexão não concluída.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          VulkarisLogo(size: 34),
          SizedBox(width: 10),
          Text('Radar de conexão'),
        ]),
        actions: [
          IconButton(
            tooltip: 'Lutas registradas',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(title: const Text('Lutas registradas')),
                body: const SessionsScreen(),
              ),
            )),
          ),
          IconButton(
            tooltip: 'Preferências',
            icon: const Icon(Icons.tune),
            onPressed: () => showPreferencesSheet(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _adapter != BluetoothAdapterState.on
            ? null
            : _scanning
                ? () => FlutterBluePlus.stopScan()
                : _startScan,
        icon: Icon(_scanning ? Icons.stop : Icons.radar),
        label: Text(_scanning ? 'Parar busca' : 'Buscar robô'),
      ),
      body: RefreshIndicator(
        onRefresh: _startScan,
        child: ListenableBuilder(
          listenable: settings,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (_supported == false)
                const _InfoCard(
                  color: SumoColors.stop,
                  icon: Icons.bluetooth_disabled,
                  text: 'Este aparelho não suporta Bluetooth Low Energy.',
                ),
              if (_adapter != BluetoothAdapterState.on && _supported != false)
                _InfoCard(
                  color: SumoColors.warning,
                  icon: Icons.bluetooth_disabled,
                  text: 'Bluetooth desligado ou sem permissão (${_adapter.name}).',
                  action: Platform.isAndroid
                      ? FilledButton(
                          onPressed: () async {
                            try {
                              await FlutterBluePlus.turnOn();
                            } catch (_) {}
                          },
                          child: const Text('Ligar'),
                        )
                      : null,
                ),
              if (_error != null)
                _InfoCard(color: SumoColors.stop, icon: Icons.error, text: _error!),
              const VulkarisHero(),
              const AppUpdateCard(),
              const _PairingHelp(),
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: const Icon(Icons.science, size: 32),
                  title: const Text('Modo demonstração (sem robô)',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: const Text(
                      'Robô simulado dentro do app para testar as telas. Começa com '
                      'TEST=1: desative em Config para poder dar START.'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _connect(null),
                ),
              ),
              const SectionTitle('Robôs encontrados'),
              if (_scanning) const LinearProgressIndicator(),
              if (_results.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _scanning
                        ? 'Procurando ${BleConstants.deviceName}…'
                        : 'Nenhum robô encontrado. Ligue o robô e toque em "Buscar robô".',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final r in _results)
                Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    leading: const Icon(Icons.smart_toy, size: 36),
                    title: Text(SumoBleService.displayName(r),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                    subtitle: Text(r.device.remoteId.str),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        RssiIndicator(rssi: r.rssi, settings: settings, dense: true),
                        Text(r.advertisementData.connectable ? 'conectar ›' : 'não conectável',
                            style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                    onTap: r.advertisementData.connectable ? () => _connect(r) : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PairingHelp extends StatelessWidget {
  const _PairingHelp();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.key),
              const SizedBox(width: 8),
              Text('Pareamento com PIN', style: Theme.of(context).textTheme.titleMedium),
            ]),
            const SizedBox(height: 8),
            const Text(
              '1. Conecte o robô ao computador pelo USB e abra o Monitor Serial: '
              'o PIN de 6 dígitos é gerado a cada boot e aparece lá.\n'
              '2. Toque no robô abaixo. O sistema do celular abrirá o diálogo de '
              'pareamento — digite o PIN ali (o app não tem campo de PIN).\n'
              '3. Vínculos já feitos podem continuar válidos após reiniciar o robô. '
              'Se o pareamento falhar após regravar o firmware, remova o robô dos '
              'dispositivos Bluetooth do celular e tente de novo.',
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.color, required this.icon, required this.text, this.action});

  final Color color;
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final fg = onColor(color);
    return Card(
      color: color,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Icon(icon, color: fg),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: fg, fontWeight: FontWeight.w700))),
          if (action != null) action!,
        ]),
      ),
    );
  }
}

/// Diálogo de progresso da conexão + pareamento.
class ConnectDialog extends StatefulWidget {
  const ConnectDialog({super.key, required this.device, required this.name});

  /// `null` conecta ao robô simulado (modo demonstração).
  final BluetoothDevice? device;
  final String name;

  @override
  State<ConnectDialog> createState() => _ConnectDialogState();
}

class _ConnectDialogState extends State<ConnectDialog> {
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    final robot = AppScope.of(context).robot;
    final device = widget.device;
    final ok = device == null
        ? await robot.connectDemo()
        : await robot.connect(device, widget.name);
    if (mounted) Navigator.of(context).pop(ok);
  }

  @override
  Widget build(BuildContext context) {
    final robot = AppScope.of(context).robot;
    return PopScope(
      canPop: false,
      child: ListenableBuilder(
        listenable: robot,
        builder: (context, _) {
          final pairing = robot.phase == LinkPhase.pairing;
          return AlertDialog(
            title: Text(widget.name),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const SizedBox(width: 28, height: 28, child: CircularProgressIndicator()),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      _cancelling
                          ? 'Cancelando…'
                          : pairing
                              ? 'Aguardando pareamento autenticado…'
                              : 'Conectando e descobrindo serviços…',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                ]),
                if (pairing) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Se o sistema pedir, digite o PIN de 6 dígitos exibido no Monitor '
                    'Serial do robô. Se já houver vínculo, a conexão segue sozinha.',
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: _cancelling
                    ? null
                    : () {
                        setState(() => _cancelling = true);
                        robot.cancelConnect();
                      },
                child: const Text('Cancelar'),
              ),
            ],
          );
        },
      ),
    );
  }
}
