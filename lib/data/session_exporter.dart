import 'dart:io';
import 'dart:ui' show Rect;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/session_models.dart';
import '../core/session_report.dart';

/// Gera arquivos CSV/JSON de uma sessão e abre a planilha de compartilhamento.
class SessionExporter {
  SessionExporter._();

  static String _baseName(SessionInfo s) {
    String two(int n) => n.toString().padLeft(2, '0');
    final t = s.startedAt;
    return 'sumo_sessao_${s.id}_${t.year}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  static Future<File> _write(String name, String content) async {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, name));
    return file.writeAsString(content, flush: true);
  }

  static Future<void> shareCsv({
    required SessionInfo session,
    required List<SampleRow> samples,
    Rect? origin,
  }) async {
    final base = _baseName(session);
    final data = await _write('$base.csv', samplesToCsv(samples));
    final cfg = await _write('${base}_config.csv', configToCsv(session.config));
    await Share.shareXFiles(
      [XFile(data.path, mimeType: 'text/csv'), XFile(cfg.path, mimeType: 'text/csv')],
      subject: 'Telemetria robô de sumô — sessão ${session.id}',
      sharePositionOrigin: origin,
    );
  }

  static Future<void> shareJson({
    required SessionInfo session,
    required SessionMetrics metrics,
    required List<SampleRow> samples,
    required List<EventRow> events,
    Rect? origin,
  }) async {
    final file = await _write(
      '${_baseName(session)}.json',
      sessionToJson(
          session: session, metrics: metrics, samples: samples, events: events),
    );
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/json')],
      subject: 'Telemetria robô de sumô — sessão ${session.id}',
      sharePositionOrigin: origin,
    );
  }
}
