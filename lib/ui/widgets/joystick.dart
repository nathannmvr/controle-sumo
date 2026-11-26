import 'package:flutter/material.dart';

/// Joystick de um dedo. Emite `Offset(direção, aceleração)` em −1..1
/// (direita e frente positivos) e volta ao centro ao soltar.
class Joystick extends StatefulWidget {
  const Joystick({super.key, required this.onChanged, this.enabled = true});

  final ValueChanged<Offset> onChanged;
  final bool enabled;

  @override
  State<Joystick> createState() => _JoystickState();
}

class _JoystickState extends State<Joystick> {
  Offset _knob = Offset.zero;
  int? _pointer;

  @override
  void didUpdateWidget(Joystick oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pointer != null) {
      _pointer = null;
      _knob = Offset.zero;
    }
  }

  void _update(Offset local, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 * 0.8;
    var d = (local - center) / radius;
    if (d.distance > 1) d = d / d.distance;
    setState(() => _knob = d);
    widget.onChanged(Offset(d.dx, -d.dy));
  }

  void _reset() {
    _pointer = null;
    setState(() => _knob = Offset.zero);
    widget.onChanged(Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (!widget.enabled || _pointer != null) return;
              _pointer = e.pointer;
              _update(e.localPosition, size);
            },
            onPointerMove: (e) {
              if (e.pointer == _pointer) _update(e.localPosition, size);
            },
            onPointerUp: (e) {
              if (e.pointer == _pointer) _reset();
            },
            onPointerCancel: (e) {
              if (e.pointer == _pointer) _reset();
            },
            child: CustomPaint(
              size: size,
              painter: _JoystickPainter(
                knob: _knob,
                enabled: widget.enabled,
                base: scheme.surfaceContainerHighest,
                line: scheme.outline,
                accent: widget.enabled ? scheme.primary : scheme.outlineVariant,
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _JoystickPainter extends CustomPainter {
  _JoystickPainter({
    required this.knob,
    required this.enabled,
    required this.base,
    required this.line,
    required this.accent,
  });

  final Offset knob;
  final bool enabled;
  final Color base;
  final Color line;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 * 0.8;
    canvas.drawCircle(c, r + 4, Paint()..color = base);
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(c, r + 4, stroke);
    canvas.drawCircle(c, r / 2, stroke..color = line.withValues(alpha: 0.5));
    canvas.drawLine(c.translate(-r, 0), c.translate(r, 0), stroke);
    canvas.drawLine(c.translate(0, -r), c.translate(0, r), stroke);

    final tp = TextPainter(
      text: TextSpan(
          text: 'FRENTE',
          style: TextStyle(color: line, fontSize: 12, fontWeight: FontWeight.w700)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c.translate(-tp.width / 2, -r - tp.height + 2));

    final knobCenter = c + knob * r;
    canvas.drawLine(c, knobCenter, Paint()
      ..color = accent.withValues(alpha: 0.6)
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round);
    canvas.drawCircle(knobCenter, r * 0.28, Paint()..color = accent);
    canvas.drawCircle(
        knobCenter,
        r * 0.28,
        Paint()
          ..color = Colors.black54
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_JoystickPainter old) =>
      old.knob != knob || old.enabled != enabled || old.accent != accent;
}
