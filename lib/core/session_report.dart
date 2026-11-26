import 'dart:convert';

import 'session_models.dart';

/// Métricas estimadas a partir dos horários de recepção no celular.
///
/// Não são medições de laboratório: incluem a latência BLE e a cadência de
/// telemetria de 500 ms do firmware.
class SessionMetrics {
  const SessionMetrics({
    required this.duration,
    required this.autonomousTime,
    required this.detectionTime,
    required this.edgeResponses,
    required this.sharpValidCounts,
    required this.sensorSamples,
    required this.disconnects,
    required this.maxStatusGap,
    required this.rangeCm,
    this.rssiMin,
    this.rssiMax,
    this.rssiAvg,
  });

  final Duration duration;
  final Duration autonomousTime;
  final Duration detectionTime;
  final List<Duration> edgeResponses;

  /// Amostras válidas (com alvo) por sensor: esquerdo, central, direito.
  final List<int> sharpValidCounts;
  final int sensorSamples;
  final int disconnects;
  final Duration maxStatusGap;
  final double rangeCm;
  final int? rssiMin;
  final int? rssiMax;
  final double? rssiAvg;

  /// Fração (0–1) do tempo autônomo com algum Sharp entre 20 cm e RANGE.
  double? get detectionRate => autonomousTime.inMilliseconds == 0
      ? null
      : detectionTime.inMilliseconds / autonomousTime.inMilliseconds;

  Duration? get edgeResponseAvg => edgeResponses.isEmpty
      ? null
      : Duration(
          microseconds: edgeResponses
                  .map((d) => d.inMicroseconds)
                  .reduce((a, b) => a + b) ~/
              edgeResponses.length);

  Duration? get edgeResponseMax => edgeResponses.isEmpty
      ? null
      : edgeResponses.reduce((a, b) => a > b ? a : b);

  /// Intervalos maiores que isso (ex.: link perdido) não contam como tempo
  /// de operação.
  static const Duration maxAttributedGap = Duration(seconds: 1);

  factory SessionMetrics.compute({
    required List<SampleRow> samples,
    required List<EventRow> events,
    required DateTime startedAt,
    DateTime? endedAt,
    double rangeCm = 95,
  }) {
    final sorted = [...samples]
      ..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));

    var autonomous = Duration.zero;
    var detection = Duration.zero;
    for (var i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      var dt = sorted[i + 1].receivedAt.difference(a.receivedAt);
      if (dt > maxAttributedGap) dt = maxAttributedGap;
      final isAutonomous = a.mode == 'A' &&
          (a.state == 'SEARCH' || a.state == 'ATTACK' || a.state == 'EDGE');
      if (!isAutonomous) continue;
      autonomous += dt;
      if (a.hasTargetWithin(rangeCm)) detection += dt;
    }

    final responses = <Duration>[];
    DateTime? edgeStart;
    for (final s in sorted) {
      if (s.edges == null) continue;
      if (s.anyEdge) {
        edgeStart ??= s.receivedAt;
      } else if (edgeStart != null) {
        responses.add(s.receivedAt.difference(edgeStart));
        edgeStart = null;
      }
    }

    final counts = [0, 0, 0];
    var sensorSamples = 0;
    for (final s in sorted.where((s) => s.source == 'sensor')) {
      sensorSamples++;
      final d = s.distances;
      for (var i = 0; i < 3; i++) {
        if (d[i] != null) counts[i]++;
      }
    }

    final rssis = sorted.map((s) => s.rssi).whereType<int>().toList();

    var maxGap = Duration.zero;
    DateTime? lastStatus;
    for (final s in sorted.where((s) => s.source == 'status')) {
      if (lastStatus != null) {
        final gap = s.receivedAt.difference(lastStatus);
        if (gap > maxGap) maxGap = gap;
      }
      lastStatus = s.receivedAt;
    }

    final end = endedAt ??
        (sorted.isEmpty ? startedAt : sorted.last.receivedAt);

    return SessionMetrics(
      duration: end.difference(startedAt),
      autonomousTime: autonomous,
      detectionTime: detection,
      edgeResponses: responses,
      sharpValidCounts: counts,
      sensorSamples: sensorSamples,
      disconnects: events.where((e) => e.kind == 'disconnect').length,
      maxStatusGap: maxGap,
      rangeCm: rangeCm,
      rssiMin: rssis.isEmpty ? null : rssis.reduce((a, b) => a < b ? a : b),
      rssiMax: rssis.isEmpty ? null : rssis.reduce((a, b) => a > b ? a : b),
      rssiAvg: rssis.isEmpty
          ? null
          : rssis.reduce((a, b) => a + b) / rssis.length,
    );
  }

  Map<String, Object?> toJson() => {
        'duration_ms': duration.inMilliseconds,
        'autonomous_ms': autonomousTime.inMilliseconds,
        'detection_ms': detectionTime.inMilliseconds,
        'detection_rate': detectionRate,
        'range_cm': rangeCm,
        'edge_responses_ms':
            edgeResponses.map((d) => d.inMilliseconds).toList(),
        'edge_response_avg_ms': edgeResponseAvg?.inMilliseconds,
        'edge_response_max_ms': edgeResponseMax?.inMilliseconds,
        'sharp_valid_counts': {
          'left': sharpValidCounts[0],
          'center': sharpValidCounts[1],
          'right': sharpValidCounts[2],
        },
        'sensor_samples': sensorSamples,
        'disconnects': disconnects,
        'max_status_gap_ms': maxStatusGap.inMilliseconds,
        'rssi_min_dbm': rssiMin,
        'rssi_max_dbm': rssiMax,
        'rssi_avg_dbm': rssiAvg,
        'note':
            'Estimativas pelo horário de recepção no celular (received_at); incluem latência BLE.',
      };
}

String _modeName(String? code) => switch (code) {
      'A' => 'AUTO',
      'M' => 'MANUAL',
      _ => '',
    };

String _csvCell(Object? v) {
  final s = v?.toString() ?? '';
  if (s.contains(',') || s.contains('"') || s.contains('\n')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

const List<String> sampleCsvHeader = [
  'received_at',
  'source',
  'state',
  'mode',
  'strategy',
  'd_left_cm',
  'd_center_cm',
  'd_right_cm',
  'edge_fe',
  'edge_fd',
  'edge_te',
  'edge_td',
  'rssi_dbm',
];

/// CSV das amostras. Distância vazia = 999 (sem alvo).
String samplesToCsv(List<SampleRow> rows) {
  final b = StringBuffer()..writeln(sampleCsvHeader.join(','));
  for (final r in rows) {
    final e = r.edges ?? '';
    String bit(int i) => e.length == 4 ? e[i] : '';
    b.writeln([
      r.receivedAt.toUtc().toIso8601String(),
      r.source,
      r.state,
      _modeName(r.mode),
      r.strategy,
      r.distanceLeft,
      r.distanceCenter,
      r.distanceRight,
      bit(0),
      bit(1),
      bit(2),
      bit(3),
      r.rssi,
    ].map(_csvCell).join(','));
  }
  return b.toString();
}

String configToCsv(Map<String, String> config) {
  final b = StringBuffer()..writeln('key,value');
  for (final e in config.entries) {
    b.writeln('${_csvCell(e.key)},${_csvCell(e.value)}');
  }
  return b.toString();
}

String sessionToJson({
  required SessionInfo session,
  required SessionMetrics metrics,
  required List<SampleRow> samples,
  required List<EventRow> events,
}) {
  final data = {
    'session': {
      'id': session.id,
      'started_at': session.startedAt.toUtc().toIso8601String(),
      'ended_at': session.endedAt?.toUtc().toIso8601String(),
      'device': session.device,
      'origin': session.origin,
      'end_reason': session.endReason,
    },
    'config': session.config,
    'metrics': metrics.toJson(),
    'events': events
        .map((e) => {
              'received_at': e.receivedAt.toUtc().toIso8601String(),
              'kind': e.kind,
              'detail': e.detail,
            })
        .toList(),
    'samples': samples
        .map((r) => {
              'received_at': r.receivedAt.toUtc().toIso8601String(),
              'source': r.source,
              'state': r.state,
              'mode': _modeName(r.mode),
              'strategy': r.strategy,
              'd_left_cm': r.distanceLeft,
              'd_center_cm': r.distanceCenter,
              'd_right_cm': r.distanceRight,
              'edges': r.edges,
              'rssi_dbm': r.rssi,
            })
        .toList(),
  };
  return const JsonEncoder.withIndent('  ').convert(data);
}
