import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// The jeepney and success seal from the Ano Tara confirmation animation.
class SuccessAnimation extends StatefulWidget {
  const SuccessAnimation({super.key, this.width = 250});

  final double width;

  @override
  State<SuccessAnimation> createState() => _SuccessAnimationState();
}

class _SuccessAnimationState extends State<SuccessAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      _started = true;
    } else if (!_started) {
      _started = true;
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Success',
    child: SizedBox(
      width: widget.width,
      height: widget.width * .9,
      child: CustomPaint(painter: _SuccessPainter(_controller)),
    ),
  );
}

class _SuccessPainter extends CustomPainter {
  _SuccessPainter(this.progress) : super(repaint: progress);

  final Animation<double> progress;
  static const _orange = Color(0xFFE34C26);
  static const _darkOrange = Color(0xFFC13A18);
  static const _ink = Color(0xFF0E1245);
  static const _confetti = [
    _orange,
    Color(0xFF1B4F8F),
    Color(0xFFFFC83D),
    _ink,
    Color(0xFFFF8A5C),
  ];

  double _interval(double time, double start, double duration) =>
      ((time - start) / duration).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 300;
    canvas.scale(scale);
    final time = progress.value * 3;

    final pop = _interval(time, 1.3, .75);
    if (pop > 0) {
      final bounce = Curves.easeOutBack.transform(pop);
      canvas.save();
      canvas.translate(150, 64 + 110 * (1 - pop));
      canvas.rotate(-50 * math.pi / 180 * (1 - pop));
      canvas.scale(bounce);
      _drawBadge(canvas, time);
      canvas.restore();
    }
    _drawConfetti(canvas, time);

    // A small dashed road anchors the vehicle.
    final road = Paint()
      ..color = _ink.withValues(alpha: .18)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (double x = 0; x < 300; x += 26) {
      canvas.drawLine(Offset(x, 230), Offset(math.min(x + 14, 300), 230), road);
    }

    // The vehicle drives in and gives a short braking nod.
    final drive = Curves.easeOutCubic.transform(_interval(time, 0, 1.25));
    final nod = _interval(time, 1.2, .55);
    final idle = math.sin(_interval(time, 1.9, 1.1) * math.pi);
    final angle =
        (nod < 1 ? -0.052 * math.sin(nod * math.pi * 2) * (1 - nod) : 0.0) -
        .007 * idle;
    final wiggle = time < 1.12
        ? -3 * math.sin(time / .16 * math.pi).abs()
        : 0.0;
    canvas.save();
    canvas.translate(35 - 345 * (1 - drive), 130 + wiggle - 2 * idle);
    canvas.translate(115, 60);
    canvas.rotate(angle);
    canvas.translate(-115, -60);
    canvas.scale(230 / 260);
    _drawJeep(canvas, time);
    canvas.restore();
  }

  void _drawJeep(Canvas canvas, double time) {
    void rect(
      double x,
      double y,
      double w,
      double h,
      double radius,
      Color color,
    ) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, w, h),
          Radius.circular(radius),
        ),
        Paint()..color = color,
      );
    }

    rect(26, 20, 156, 14, 6, _darkOrange);
    rect(20, 32, 176, 56, 8, _orange);
    final front = Path()
      ..moveTo(196, 52)
      ..lineTo(224, 52)
      ..quadraticBezierTo(240, 54, 244, 70)
      ..lineTo(244, 88)
      ..lineTo(196, 88)
      ..close();
    canvas.drawPath(front, Paint()..color = _orange);
    final windshield = Path()
      ..moveTo(184, 40)
      ..lineTo(198, 40)
      ..lineTo(210, 52)
      ..lineTo(184, 52)
      ..close();
    canvas.drawPath(windshield, Paint()..color = Colors.white);
    for (final x in [32.0, 68.0, 104.0, 140.0]) {
      rect(x, 40, 30, 18, 4, Colors.white);
    }
    rect(20, 80, 176, 4, 0, _darkOrange);
    final label = TextPainter(
      text: const TextSpan(
        text: 'ANO TARA',
        style: TextStyle(
          fontFamily: 'Urbanist',
          fontSize: 14,
          fontWeight: FontWeight.w800,
          fontStyle: FontStyle.italic,
          color: Colors.white,
          letterSpacing: 1.5,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, const Offset(34, 62));
    label.dispose();
    rect(226, 62, 8, 18, 2, Colors.white.withValues(alpha: .9));
    canvas.drawCircle(
      const Offset(238, 58),
      5,
      Paint()..color = const Color(0xFFFFC83D),
    );
    rect(232, 86, 22, 6, 3, _ink);
    for (final x in [64.0, 208.0]) {
      canvas.save();
      canvas.translate(x, 92);
      canvas.rotate(time < 1.12 ? time / .28 * math.pi * 2 : 0);
      canvas.drawCircle(Offset.zero, 16, Paint()..color = _ink);
      canvas.drawCircle(Offset.zero, 7, Paint()..color = Colors.white);
      final spoke = Paint()
        ..color = Colors.white
        ..strokeWidth = 3;
      canvas.drawLine(const Offset(0, -12), const Offset(0, 12), spoke);
      canvas.drawLine(const Offset(-12, 0), const Offset(12, 0), spoke);
      canvas.restore();
    }
  }

  void _drawBadge(Canvas canvas, double time) {
    final badge = Path();
    for (var i = 0; i <= 180; i++) {
      final t = i / 180 * math.pi * 2;
      final r = (40 + 4.5 * math.cos(t * 10)) * 1.28;
      final p = Offset(r * math.cos(t), r * math.sin(t));
      if (i == 0) {
        badge.moveTo(p.dx, p.dy);
      } else {
        badge.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(badge..close(), Paint()..color = _orange);
    final tick = _interval(time, 1.6, .8);
    if (tick > 0) {
      final tickScale = tick < .35
          ? lerpDouble(0, 1.45, tick / .35)!
          : tick < .55
          ? lerpDouble(1.45, .8, (tick - .35) / .2)!
          : tick < .75
          ? lerpDouble(.8, 1.12, (tick - .55) / .2)!
          : lerpDouble(1.12, 1, (tick - .75) / .25)!;
      canvas.save();
      canvas.scale(tickScale);
      final check = Path()
        ..moveTo(-17 * 1.28, 1 * 1.28)
        ..lineTo(-5 * 1.28, 13 * 1.28)
        ..lineTo(18 * 1.28, -12 * 1.28);
      canvas.drawPath(
        check,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9 * 1.28
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.restore();
    }
    final ring = _interval(time, 1.65, .8);
    if (ring > 0 && ring < 1) {
      canvas.drawCircle(
        Offset.zero,
        64 * (.8 + .9 * ring),
        Paint()
          ..color = _orange.withValues(alpha: .7 * (1 - ring))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
    }
  }

  void _drawConfetti(Canvas canvas, double time) {
    final random = math.Random(8);
    for (var i = 0; i < 24; i++) {
      final angle = i / 24 * math.pi * 2 + random.nextDouble() * .3;
      final distance = 80 + random.nextDouble() * 60;
      final rotation = (random.nextDouble() * 540 - 270) * math.pi / 180;
      final flight = _interval(time, 1.55, .9 + random.nextDouble() * .4);
      if (flight <= 0 || flight >= 1) continue;
      final travel = Curves.easeOutCubic.transform(flight);
      canvas.save();
      canvas.translate(
        150 + math.cos(angle) * distance * travel,
        64 + math.sin(angle) * distance * .8 * travel + 46 * flight,
      );
      canvas.rotate(rotation * flight);
      final dot = Paint()
        ..color = _confetti[i % _confetti.length].withValues(alpha: 1 - flight);
      if (i % 3 == 0) {
        canvas.drawCircle(Offset.zero, 4, dot);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(-4, -4, 8, 8),
            const Radius.circular(2),
          ),
          dot,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SuccessPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
