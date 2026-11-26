String _two(int n) => n.toString().padLeft(2, '0');

String fmtTime(DateTime t, {bool millis = false}) {
  final base = '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
  return millis ? '$base.${t.millisecond.toString().padLeft(3, '0')}' : base;
}

String fmtDateTime(DateTime t) =>
    '${_two(t.day)}/${_two(t.month)}/${t.year} ${fmtTime(t)}';

String fmtDuration(Duration? d) {
  if (d == null) return '—';
  if (d.inMinutes >= 1) {
    return '${d.inMinutes} min ${_two(d.inSeconds % 60)} s';
  }
  if (d.inSeconds >= 10) return '${d.inSeconds} s';
  return '${(d.inMilliseconds / 1000).toStringAsFixed(2)} s';
}

String fmtMs(Duration? d) => d == null ? '—' : '${d.inMilliseconds} ms';

String fmtPercent(double? v) =>
    v == null ? '—' : '${(v * 100).toStringAsFixed(1)} %';
