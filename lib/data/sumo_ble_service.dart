import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../core/ble_constants.dart';
import '../core/protocol.dart';
import 'robot_link.dart';

/// Camada de dados BLE: conexão, assinaturas de Notify e escrita de comandos.
///
/// O pareamento (PIN) é conduzido pelo sistema operacional quando o app
/// acessa a característica Comando, que exige autenticação.
class SumoBleService implements RobotLink {
  static final Guid serviceGuid = Guid(BleConstants.serviceUuid);
  static final Guid commandGuid = Guid(BleConstants.charCommandUuid);
  static final Guid statusGuid = Guid(BleConstants.charStatusUuid);
  static final Guid sensorsGuid = Guid(BleConstants.charSensorsUuid);
  static final Guid responseGuid = Guid(BleConstants.charResponseUuid);

  BluetoothDevice? _device;
  BluetoothCharacteristic? _cmdChar;
  BluetoothCharacteristic? _statusChar;
  BluetoothCharacteristic? _sensorChar;
  BluetoothCharacteristic? _responseChar;
  final List<StreamSubscription<List<int>>> _valueSubs = [];
  StreamSubscription<BluetoothConnectionState>? _connSub;

  final _statusController = StreamController<RobotStatusModel>.broadcast();
  final _sensorController = StreamController<RobotSensorModel>.broadcast();
  final _responseController = StreamController<RobotResponse>.broadcast();
  final _parseErrorController = StreamController<String>.broadcast();
  final _linkLostController = StreamController<void>.broadcast();

  /// Serializa as escritas GATT (uma por vez).
  Future<void> _writeChain = Future<void>.value();

  @override
  Stream<RobotStatusModel> get statusStream => _statusController.stream;
  @override
  Stream<RobotSensorModel> get sensorStream => _sensorController.stream;
  @override
  Stream<RobotResponse> get responseStream => _responseController.stream;
  @override
  Stream<String> get parseErrors => _parseErrorController.stream;

  /// Emite quando o link cai sem que o app tenha pedido a desconexão.
  @override
  Stream<void> get linkLost => _linkLostController.stream;

  BluetoothDevice? get device => _device;

  @override
  bool get isConnected => _device?.isConnected == true && _cmdChar != null;

  static String displayName(ScanResult r) {
    final adv = r.advertisementData.advName;
    if (adv.isNotEmpty) return adv;
    final platform = r.device.platformName;
    if (platform.isNotEmpty) return platform;
    return r.device.remoteId.str;
  }

  /// Filtra pelo Service UUID anunciado ou pelo prefixo `SUMO` no nome.
  static bool isSumoCandidate(ScanResult r) {
    if (r.advertisementData.serviceUuids.contains(serviceGuid)) return true;
    final adv = r.advertisementData.advName.toUpperCase();
    final platform = r.device.platformName.toUpperCase();
    return adv.startsWith(BleConstants.namePrefix) ||
        platform.startsWith(BleConstants.namePrefix);
  }

  Future<void> connect(BluetoothDevice device) async {
    await disconnect();
    _device = device;
    try {
      // mtu: null => não pede MTU maior; os pacotes cabem no MTU padrão (23).
      await device.connect(
        autoConnect: false,
        mtu: null,
        timeout: const Duration(seconds: 15),
      );

      final services = await device.discoverServices();
      BluetoothService? target;
      for (final s in services) {
        if (s.uuid == serviceGuid) target = s;
      }
      if (target == null) {
        throw StateError(
            'Serviço do robô de sumô não encontrado neste dispositivo.');
      }

      for (final c in target.characteristics) {
        if (c.uuid == commandGuid) _cmdChar = c;
        if (c.uuid == statusGuid) _statusChar = c;
        if (c.uuid == sensorsGuid) _sensorChar = c;
        if (c.uuid == responseGuid) _responseChar = c;
      }
      if (_cmdChar == null ||
          _statusChar == null ||
          _sensorChar == null ||
          _responseChar == null) {
        throw StateError('Características BLE necessárias não localizadas.');
      }

      // Criar os listeners antes de ativar Notify evita perder a 1ª mensagem.
      _valueSubs.add(_statusChar!.onValueReceived.listen(_onStatusValue));
      _valueSubs.add(_sensorChar!.onValueReceived.listen(_onSensorValue));
      _valueSubs.add(_responseChar!.onValueReceived.listen(_onResponseValue));

      await _statusChar!.setNotifyValue(true);
      await _sensorChar!.setNotifyValue(true);
      await _responseChar!.setNotifyValue(true);

      _connSub = device.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected) _handleLinkLost();
      });

      // Leitura inicial (READ também chega em onValueReceived).
      try {
        await _statusChar!.read();
        await _sensorChar!.read();
      } catch (_) {
        // Não é crítico: as notificações chegam a cada 500 ms.
      }
    } catch (_) {
      await _teardown(disconnectDevice: true);
      rethrow;
    }
  }

  /// No Android, inicia o vínculo explicitamente (o sistema mostra o diálogo
  /// de PIN). No iOS o pareamento é disparado ao escrever no Comando.
  @override
  Future<void> ensureBond() async {
    final d = _device;
    if (d == null || !Platform.isAndroid) return;
    try {
      await d.createBond(timeout: 90);
    } catch (_) {
      // Já vinculado ou o sistema pedirá o PIN na primeira escrita.
    }
  }

  /// Escreve um comando (com confirmação GATT). A confirmação GATT não
  /// significa que o firmware aceitou: veja a característica Resposta.
  @override
  Future<void> write(String command, {int timeoutSeconds = 15}) {
    final characteristic = _cmdChar;
    if (!isConnected || characteristic == null) {
      return Future<void>.error(StateError('Robô não conectado.'));
    }
    final completer = Completer<void>();
    _writeChain = _writeChain.then((_) async {
      try {
        await characteristic.write(
          utf8.encode(command),
          withoutResponse: false,
          timeout: timeoutSeconds,
        );
        completer.complete();
      } catch (e, s) {
        completer.completeError(e, s);
      }
    });
    return completer.future;
  }

  /// Relê a característica Resposta (o valor também chega pelo stream).
  @override
  Future<void> readResponse() async {
    try {
      await _responseChar?.read();
    } catch (_) {}
  }

  @override
  Future<int?> readRssi() async {
    final d = _device;
    if (d == null || !d.isConnected) return null;
    try {
      return await d.readRssi();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> disconnect() => _teardown(disconnectDevice: true);

  Future<void> dispose() async {
    await disconnect();
    await _statusController.close();
    await _sensorController.close();
    await _responseController.close();
    await _parseErrorController.close();
    await _linkLostController.close();
  }

  // ---------------------------------------------------------------------

  static String _decode(List<int> value) => utf8
      .decode(value, allowMalformed: true)
      .replaceAll('\u0000', '')
      .trim();

  void _onStatusValue(List<int> value) {
    final text = _decode(value);
    if (text.isEmpty) return;
    try {
      _statusController.add(RobotStatusModel.fromRawString(text));
    } on FormatException catch (e) {
      _parseErrorController.add(e.message);
    }
  }

  void _onSensorValue(List<int> value) {
    final text = _decode(value);
    if (text.isEmpty) return;
    try {
      _sensorController.add(RobotSensorModel.fromRawString(text));
    } on FormatException catch (e) {
      _parseErrorController.add(e.message);
    }
  }

  void _onResponseValue(List<int> value) {
    final text = _decode(value);
    if (text.isEmpty) return;
    _responseController.add(RobotResponse.parse(text));
  }

  void _handleLinkLost() {
    if (_device == null) return;
    _teardown(disconnectDevice: false);
    _linkLostController.add(null);
  }

  Future<void> _teardown({required bool disconnectDevice}) async {
    final device = _device;
    final connSub = _connSub;
    _connSub = null;
    _device = null;
    _cmdChar = _statusChar = _sensorChar = _responseChar = null;
    final subs = List.of(_valueSubs);
    _valueSubs.clear();

    await connSub?.cancel();
    for (final s in subs) {
      await s.cancel();
    }
    if (disconnectDevice && device != null) {
      try {
        await device.disconnect();
      } catch (_) {}
    }
  }
}
