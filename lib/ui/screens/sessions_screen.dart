import 'package:flutter/material.dart';

import '../../core/session_models.dart';
import '../../core/session_report.dart';
import '../../data/session_exporter.dart';
import '../app_scope.dart';
import '../format.dart';
import '../widgets/common.dart';

/// Lista de lutas/sessões registradas.
class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  Future<List<SessionInfo>>? _future;
  int _revision = -1;

  void _reload() {
    setState(() => _future = AppScope.of(context).store.listSessions());
  }

  @override
  Widget build(BuildContext context) {
    final recorder = AppScope.of(context).recorder;
    return ListenableBuilder(
      listenable: recorder,
      builder: (context, _) {
        if (_revision != recorder.revision || _future == null) {
          _revision = recorder.revision;
          _future = AppScope.of(context).store.listSessions();
        }
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: FutureBuilder<List<SessionInfo>>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) {
                return ListView(children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Erro ao ler o banco local: ${snap.error}'),
                  ),
                ]);
              }
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final sessions = snap.data!;
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (recorder.recording)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.fiber_manual_record, color: Colors.red),
                        title: Text('Gravando agora — ${recorder.sampleCount} amostras'),
                      ),
                    ),
                  if (sessions.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Nenhuma luta registrada. As partidas são gravadas automaticamente '
                        'do START até o robô voltar a STOP; também é possível gravar '
                        'manualmente na aba Sensores.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final s in sessions)
                    Card(
                      child: ListTile(
                        leading: Icon(s.origin == 'manual' ? Icons.science : Icons.sports_mma, size: 32),
                        title: Text('#${s.id}  ${fmtDateTime(s.startedAt)}',
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(
                          '${fmtDuration(s.duration)} • ${s.origin == 'manual' ? 'manual' : 'automática'}'
                          ' • fim: ${s.endReason ?? 'incompleta'} • ${s.sampleCount} amostras',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => SessionDetailScreen(session: s),
                          ));
                          if (mounted) _reload();
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _SessionData {
  const _SessionData(this.samples, this.events, this.metrics);
  final List<SampleRow> samples;
  final List<EventRow> events;
  final SessionMetrics metrics;
}

/// Métricas estimadas e exportação de uma sessão.
class SessionDetailScreen extends StatefulWidget {
  const SessionDetailScreen({super.key, required this.session});

  final SessionInfo session;

  @override
  State<SessionDetailScreen> createState() => _SessionDetailScreenState();
}

class _SessionDetailScreenState extends State<SessionDetailScreen> {
  late Future<_SessionData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_SessionData> _load() async {
    final store = AppScope.of(context).store;
    final s = widget.session;
    final samples = await store.samples(s.id);
    final events = await store.events(s.id);
    final range = double.tryParse(s.config['RANGE'] ?? '') ?? 95.0;
    final metrics = SessionMetrics.compute(
      samples: samples,
      events: events,
      startedAt: s.startedAt,
      endedAt: s.endedAt,
      rangeCm: range,
    );
    return _SessionData(samples, events, metrics);
  }

  Rect? _origin(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Excluir sessão #${widget.session.id}?',
      message: 'As amostras desta sessão serão apagadas do celular. Não é possível desfazer.',
      confirmLabel: 'Excluir',
      danger: true,
    );
    if (!ok || !mounted) return;
    await AppScope.of(context).store.deleteSession(widget.session.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return Scaffold(
      appBar: AppBar(
        title: Text('Sessão #${s.id}'),
        actions: [
          IconButton(tooltip: 'Excluir', icon: const Icon(Icons.delete), onPressed: _delete),
        ],
      ),
      body: FutureBuilder<_SessionData>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Erro: ${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final data = snap.data!;
          final m = data.metrics;
          final avgRssi = m.rssiAvg;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('${fmtDateTime(s.startedAt)} • ${s.device ?? ''}'),
              Text('Fim: ${s.endReason ?? 'incompleta'} • ${data.samples.length} amostras'),
              const SectionTitle('Métricas estimadas'),
              Card(
                child: Column(children: [
                  _metric('Duração', fmtDuration(m.duration)),
                  _metric('Tempo autônomo (SEARCH/ATTACK/EDGE)', fmtDuration(m.autonomousTime)),
                  _metric('Taxa de detecção (Sharp ≤ ${m.rangeCm.toStringAsFixed(0)} cm)',
                      fmtPercent(m.detectionRate)),
                  _metric('Respostas à borda', '${m.edgeResponses.length}'),
                  _metric('Resposta à borda média / máx.',
                      '${fmtMs(m.edgeResponseAvg)} / ${fmtMs(m.edgeResponseMax)}'),
                  _metric('Amostras com alvo Esq / Cen / Dir',
                      '${m.sharpValidCounts[0]} / ${m.sharpValidCounts[1]} / ${m.sharpValidCounts[2]}'
                      ' de ${m.sensorSamples}'),
                  _metric('RSSI mín / méd / máx',
                      m.rssiMin == null
                          ? '—'
                          : '${m.rssiMin} / ${avgRssi!.toStringAsFixed(0)} / ${m.rssiMax} dBm'),
                  _metric('Desconexões', '${m.disconnects}'),
                  _metric('Maior intervalo entre status', fmtMs(m.maxStatusGap)),
                ]),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Estimativas pelo horário de recepção no celular (received_at): incluem a '
                  'latência BLE e a cadência de 500 ms da telemetria. Não são medições de laboratório.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              const SectionTitle('Configuração no início da sessão'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: s.config.isEmpty
                      ? const Text('Configuração não lida.')
                      : Wrap(
                          spacing: 14,
                          runSpacing: 6,
                          children: [
                            for (final e in s.config.entries)
                              Text('${e.key}=${e.value}',
                                  style: const TextStyle(fontFamily: 'monospace')),
                          ],
                        ),
                ),
              ),
              const SectionTitle('Exportar'),
              Row(children: [
                Expanded(
                  child: Builder(
                    builder: (btnContext) => FilledButton.icon(
                      onPressed: () => SessionExporter.shareCsv(
                        session: s,
                        samples: data.samples,
                        origin: _origin(btnContext),
                      ),
                      icon: const Icon(Icons.table_chart),
                      label: const Text('CSV'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Builder(
                    builder: (btnContext) => FilledButton.icon(
                      onPressed: () => SessionExporter.shareJson(
                        session: s,
                        metrics: m,
                        samples: data.samples,
                        events: data.events,
                        origin: _origin(btnContext),
                      ),
                      icon: const Icon(Icons.data_object),
                      label: const Text('JSON'),
                    ),
                  ),
                ),
              ]),
              if (data.events.isNotEmpty) ...[
                const SectionTitle('Eventos'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final e in data.events)
                          Text('${fmtTime(e.receivedAt, millis: true)}  ${e.kind}  ${e.detail}',
                              style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _metric(String label, String value) => ListTile(
        dense: true,
        title: Text(label),
        trailing: Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
      );
}
