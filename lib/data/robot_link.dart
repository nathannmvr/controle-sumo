import '../core/protocol.dart';

/// Canal de comunicação com o robô: BLE real ([SumoBleService]) ou o
/// simulador do modo demonstração ([SimulatedRobot]).
abstract class RobotLink {
  Stream<RobotStatusModel> get statusStream;
  Stream<RobotSensorModel> get sensorStream;
  Stream<RobotResponse> get responseStream;
  Stream<String> get parseErrors;

  /// Emite quando o link cai sem que o app tenha pedido a desconexão.
  Stream<void> get linkLost;

  bool get isConnected;

  /// Garante o vínculo/pareamento antes da primeira escrita protegida.
  Future<void> ensureBond();

  /// Escreve um comando na característica Comando.
  Future<void> write(String command, {int timeoutSeconds = 15});

  /// Relê a característica Resposta (o valor chega em [responseStream]).
  Future<void> readResponse();

  Future<int?> readRssi();

  Future<void> disconnect();
}
