import 'package:flutter/material.dart';

import '../../core/protocol.dart';
import '../theme.dart';

/// Três sensores Sharp: valor em cm e barra de proximidade.
class SharpPanel extends StatelessWidget {
  const SharpPanel({super.key, required this.sensors, required this.rangeCm});

  final RobotSensorModel? sensors;
  final double rangeCm;

  @override
  Widget build(BuildContext context) {
    final d = sensors?.distances ?? const <int?>[null, null, null];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: _SharpColumn(label: 'ESQUERDO', distance: d[0], rangeCm: rangeCm, color: SumoColors.sharpLeft)),
        Expanded(child: _SharpColumn(label: 'CENTRAL', distance: d[1], rangeCm: rangeCm, color: SumoColors.sharpCenter)),
        Expanded(child: _SharpColumn(label: 'DIREITO', distance: d[2], rangeCm: rangeCm, color: SumoColors.sharpRight)),
      ],
    );
  }
}

class _SharpColumn extends StatelessWidget {
  const _SharpColumn({
    required this.label,
    required this.distance,
    required this.rangeCm,
    required this.color,
  });

  final String label;
  final int? distance;
  final double rangeCm;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final d = distance;
    final inRange = d != null && d <= rangeCm;
    // Mais perto => barra mais alta.
    final fraction = d == null
        ? 0.0
        : ((RobotSensorModel.maxDistanceCm - d) /
                (RobotSensorModel.maxDistanceCm - RobotSensorModel.minDistanceCm))
            .clamp(0.06, 1.0);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1)),
        const SizedBox(height: 4),
        Text(
          d == null ? '---' : '$d cm',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w900,
            color: inRange ? SumoColors.ledGreen : null,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 120,
          width: 54,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: color, width: 2),
          ),
          alignment: Alignment.bottomCenter,
          child: FractionallySizedBox(
            heightFactor: fraction,
            widthFactor: 1,
            child: Container(
              decoration: BoxDecoration(
                color: inRange ? SumoColors.ledGreen : color.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          d == null ? 'sem alvo' : (inRange ? 'ALVO' : 'fora do RANGE'),
          style: TextStyle(
            fontSize: 13,
            fontWeight: inRange ? FontWeight.w900 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// Histórico recente das três distâncias (eixo y: 0–150 cm).
class SharpHistoryChart extends StatelessWidget {
  const SharpHistoryChart({
    super.key,
    required this.history,
    required this.rangeCm,
    required this.capacity,
  });

  final List<RobotSensorModel> history;
  final double rangeCm;
  final int capacity;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 140,
          width: double.infinity,
          child: CustomPaint(
            painter: _HistoryPainter(
              history: history,
              rangeCm: rangeCm,
              capacity: capacity,
              grid: scheme.outlineVariant,
              label: scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Wrap(
          spacing: 16,
          children: [
            _Legend(color: SumoColors.sharpLeft, text: 'Esquerdo'),
            _Legend(color: SumoColors.sharpCenter, text: 'Central'),
            _Legend(color: SumoColors.sharpRight, text: 'Direito'),
            _Legend(color: SumoColors.ledGreen, text: 'RANGE', dashed: true),
          ],
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text, this.dashed = false});

  final Color color;
  final String text;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 18, height: dashed ? 2 : 4, color: color),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontSize: 13)),
        ],
      );
}

class _HistoryPainter extends CustomPainter {
  _HistoryPainter({
    required this.history,
    required this.rangeCm,
    required this.capacity,
    required this.grid,
    required this.label,
  });

  final List<RobotSensorModel> history;
  final double rangeCm;
  final int capacity;
  final Color grid;
  final Color label;

  static const double maxCm = 150;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 34.0;
    final plot = Rect.fromLTWH(left, 4, size.width - left - 4, size.height - 8);
    double y(num cm) => plot.bottom - (cm / maxCm) * plot.height;

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final cm in [0, 50, 100, 150]) {
      final yy = y(cm);
      canvas.drawLine(Offset(plot.left, yy), Offset(plot.right, yy), gridPaint);
      final tp = TextPainter(
        text: TextSpan(text: '$cm', style: TextStyle(color: label, fontSize: 11)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, yy - tp.height / 2));
    }

    // Linha tracejada do RANGE.
    final rangePaint = Paint()
      ..color = SumoColors.ledGreen
      ..strokeWidth = 2;
    final ry = y(rangeCm.clamp(0, maxCm));
    for (var x = plot.left; x < plot.right; x += 10) {
      final end = x + 5 > plot.right ? plot.right : x + 5;
      canvas.drawLine(Offset(x, ry), Offset(end, ry), rangePaint);
    }

    if (history.isEmpty) return;
    final step = plot.width / (capacity - 1);
    final offset = capacity - history.length;
    const colors = [SumoColors.sharpLeft, SumoColors.sharpCenter, SumoColors.sharpRight];
    for (var sensor = 0; sensor < 3; sensor++) {
      final paint = Paint()
        ..color = colors[sensor]
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round;
      Path? path;
      for (var i = 0; i < history.length; i++) {
        final d = history[i].distances[sensor];
        final x = plot.left + (offset + i) * step;
        if (d == null) {
          if (path != null) canvas.drawPath(path, paint);
          path = null;
          continue;
        }
        final p = Offset(x, y(d));
        if (path == null) {
          path = Path()..moveTo(p.dx, p.dy);
          canvas.drawCircle(p, 1.8, Paint()..color = colors[sensor]);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      if (path != null) canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_HistoryPainter old) => true;
}

/// Silhueta do chassi com os 4 sensores de borda TCRT5000.
class EdgeChassis extends StatelessWidget {
  const EdgeChassis({super.key, required this.borders});

  /// FE, FD, TE, TD; `null` sem dados.
  final List<bool>? borders;

  @override
  Widget build(BuildContext context) {
    final b = borders;
    final scheme = Theme.of(context).colorScheme;
    Widget tag(String name, int i) => _EdgeTag(name: name, onLine: b?[i]);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          height: 230,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [tag('FE', 0), tag('TE', 2)],
          ),
        ),
        const SizedBox(width: 10),
        Container(
          width: 140,
          height: 230,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: scheme.outline, width: 3),
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('F R E N T E', style: TextStyle(fontWeight: FontWeight.w900)),
              Icon(Icons.navigation, size: 48),
              Text('CHASSI', style: TextStyle(fontSize: 12)),
              Text('T R Á S', style: TextStyle(fontWeight: FontWeight.w900)),
            ],
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          height: 230,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [tag('FD', 1), tag('TD', 3)],
          ),
        ),
      ],
    );
  }
}

class _EdgeTag extends StatelessWidget {
  const _EdgeTag({required this.name, required this.onLine});

  final String name;
  final bool? onLine;

  @override
  Widget build(BuildContext context) {
    final line = onLine;
    final Color bg;
    final Color fg;
    final String text;
    if (line == null) {
      bg = Colors.grey.shade700;
      fg = Colors.white;
      text = '$name:--';
    } else if (line) {
      bg = Colors.white;
      fg = Colors.black;
      text = '$name:LIN';
    } else {
      bg = Colors.black;
      fg = SumoColors.ledGreen;
      text = '$name:OK';
    }
    return Container(
      width: 84,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: line == true ? SumoColors.ledRed : SumoColors.ledGreen,
          width: line == true ? 4 : 2,
        ),
        boxShadow: line == true
            ? [BoxShadow(color: SumoColors.ledYellow.withValues(alpha: 0.8), blurRadius: 14)]
            : null,
      ),
      alignment: Alignment.center,
      child: Text(text, style: TextStyle(color: fg, fontWeight: FontWeight.w900, fontSize: 16)),
    );
  }
}
