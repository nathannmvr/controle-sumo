import 'dart:convert';

/// Sessão (luta ou gravação manual) armazenada localmente.
class SessionInfo {
  const SessionInfo({
    required this.id,
    required this.startedAt,
    required this.origin,
    this.endedAt,
    this.device,
    this.endReason,
    this.configJson,
    this.sampleCount = 0,
  });

  final int id;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String? device;

  /// `auto` (iniciada pela partida do robô) ou `manual` (botão Gravar).
  final String origin;
  final String? endReason;
  final String? configJson;
  final int sampleCount;

  Duration? get duration => endedAt?.difference(startedAt);

  Map<String, String> get config {
    final raw = configJson;
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return const {};
    }
  }

  factory SessionInfo.fromMap(Map<String, Object?> m) => SessionInfo(
        id: m['id']! as int,
        startedAt: DateTime.parse(m['started_at']! as String).toLocal(),
        endedAt: m['ended_at'] == null
            ? null
            : DateTime.parse(m['ended_at']! as String).toLocal(),
        device: m['device'] as String?,
        origin: (m['origin'] as String?) ?? 'auto',
        endReason: m['end_reason'] as String?,
        configJson: m['config_json'] as String?,
        sampleCount: (m['sample_count'] as int?) ?? 0,
      );
}

/// Amostra gravada: snapshot de status + sensores no instante de recepção.
class SampleRow {
  const SampleRow({
    required this.receivedAt,
    required this.source,
    this.state,
    this.mode,
    this.strategy,
    this.distanceLeft,
    this.distanceCenter,
    this.distanceRight,
    this.edges,
    this.rssi,
  });

  final DateTime receivedAt;

  /// `status` ou `sensor` (qual notificação gerou a linha).
  final String source;
  final String? state;

  /// `A` ou `M`.
  final String? mode;
  final String? strategy;
  final int? distanceLeft;
  final int? distanceCenter;
  final int? distanceRight;

  /// Quatro dígitos FE, FD, TE, TD (ex.: `0100`).
  final String? edges;
  final int? rssi;

  List<int?> get distances => [distanceLeft, distanceCenter, distanceRight];

  bool get anyEdge => edges != null && edges!.contains('1');

  bool hasTargetWithin(double rangeCm) =>
      distances.any((d) => d != null && d >= 20 && d <= rangeCm);

  Map<String, Object?> toMap() => {
        'received_at': receivedAt.toUtc().toIso8601String(),
        'source': source,
        'state': state,
        'mode': mode,
        'strategy': strategy,
        'd_left': distanceLeft,
        'd_center': distanceCenter,
        'd_right': distanceRight,
        'edges': edges,
        'rssi': rssi,
      };

  factory SampleRow.fromMap(Map<String, Object?> m) => SampleRow(
        receivedAt: DateTime.parse(m['received_at']! as String).toLocal(),
        source: m['source']! as String,
        state: m['state'] as String?,
        mode: m['mode'] as String?,
        strategy: m['strategy'] as String?,
        distanceLeft: m['d_left'] as int?,
        distanceCenter: m['d_center'] as int?,
        distanceRight: m['d_right'] as int?,
        edges: m['edges'] as String?,
        rssi: m['rssi'] as int?,
      );
}

/// Evento de sessão (desconexão, comando, mudança de estado).
class EventRow {
  const EventRow({
    required this.receivedAt,
    required this.kind,
    this.detail = '',
  });

  final DateTime receivedAt;
  final String kind;
  final String detail;

  Map<String, Object?> toMap() => {
        'received_at': receivedAt.toUtc().toIso8601String(),
        'kind': kind,
        'detail': detail,
      };

  factory EventRow.fromMap(Map<String, Object?> m) => EventRow(
        receivedAt: DateTime.parse(m['received_at']! as String).toLocal(),
        kind: m['kind']! as String,
        detail: (m['detail'] as String?) ?? '',
      );
}
