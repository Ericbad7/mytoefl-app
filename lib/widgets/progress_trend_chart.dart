import 'dart:math';

import 'package:flutter/material.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

class TrendPoint {
  final String label;
  final double valuePct; // 0..100

  const TrendPoint({required this.label, required this.valuePct});
}

/// Phase 5: Lightweight zero-dependency longitudinal progress trend chart
/// displaying real session & simulation accuracy against the learner's target.
class ProgressTrendChart extends StatelessWidget {
  const ProgressTrendChart({
    super.key,
    required this.points,
    required this.targetPct,
    this.title = 'Évolution récente (%)',
  });

  final List<TrendPoint> points;
  final double targetPct;
  final String title;

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: HexColor(neutral40)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: HexColor(neutral90),
                ),
              ),
              Text(
                'Cible : ${targetPct.round()} %',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF2E7D32),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (points.length < 2)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  'Complète au moins 2 séances ou simulations pour afficher ta courbe de progression.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: HexColor(neutral60)),
                ),
              ),
            )
          else
            SizedBox(
              height: 130,
              width: double.infinity,
              child: CustomPaint(
                painter: _TrendLinePainter(
                  points: points,
                  targetPct: targetPct,
                  lineColor: primary,
                ),
              ),
            ),
          if (points.length >= 2) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  points.first.label,
                  style: TextStyle(fontSize: 10.5, color: HexColor(neutral50)),
                ),
                Text(
                  'Dernier : ${points.last.valuePct.round()} %',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: primary,
                  ),
                ),
                Text(
                  points.last.label,
                  style: TextStyle(fontSize: 10.5, color: HexColor(neutral50)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TrendLinePainter extends CustomPainter {
  _TrendLinePainter({
    required this.points,
    required this.targetPct,
    required this.lineColor,
  });

  final List<TrendPoint> points;
  final double targetPct;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    const padV = 12.0;
    const padH = 10.0;
    final w = max(1.0, size.width - padH * 2);
    final h = max(1.0, size.height - padV * 2);

    // Grid lines (25%, 50%, 75%)
    final gridPaint = Paint()
      ..color = const Color(0xFFEAECEF)
      ..strokeWidth = 1;
    for (final level in [0.25, 0.5, 0.75]) {
      final y = padV + h * (1.0 - level);
      canvas.drawLine(Offset(padH, y), Offset(size.width - padH, y), gridPaint);
    }

    // Target dashed horizontal line
    final targetY = padV + h * (1.0 - (targetPct / 100.0).clamp(0.0, 1.0));
    final targetPaint = Paint()
      ..color = const Color(0xFF2E7D32).withValues(alpha: 0.6)
      ..strokeWidth = 1.4;
    for (double x = padH; x < size.width - padH; x += 10) {
      canvas.drawLine(
        Offset(x, targetY),
        Offset(min(x + 5, size.width - padH), targetY),
        targetPaint,
      );
    }

    // Compute coordinates
    final coords = <Offset>[];
    for (int i = 0; i < points.length; i++) {
      final x = padH + (i / max(1, points.length - 1)) * w;
      final y =
          padV + h * (1.0 - (points[i].valuePct / 100.0).clamp(0.0, 1.0));
      coords.add(Offset(x, y));
    }

    // Subtle fill area under curve
    final fillPath = Path()..moveTo(coords.first.dx, size.height - padV);
    for (final c in coords) {
      fillPath.lineTo(c.dx, c.dy);
    }
    fillPath
      ..lineTo(coords.last.dx, size.height - padV)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.22),
          lineColor.withValues(alpha: 0.02),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    // Line stroke
    final linePath = Path()..moveTo(coords.first.dx, coords.first.dy);
    for (int i = 1; i < coords.length; i++) {
      linePath.lineTo(coords[i].dx, coords[i].dy);
    }
    final strokePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);

    // Dots
    final dotFill = Paint()..color = lineColor;
    final dotBorder = Paint()..color = Colors.white;
    for (final c in coords) {
      canvas.drawCircle(c, 4.5, dotBorder);
      canvas.drawCircle(c, 3.2, dotFill);
    }
  }

  @override
  bool shouldRepaint(covariant _TrendLinePainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.targetPct != targetPct;
  }
}
