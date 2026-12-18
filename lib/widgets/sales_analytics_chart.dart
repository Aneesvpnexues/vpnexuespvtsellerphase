import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

class SalesAnalyticsChart extends StatelessWidget {
  const SalesAnalyticsChart({super.key, required this.dataPoints});

  final List<double> dataPoints;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 160,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.darkCard,
        borderRadius: BorderRadius.circular(16),
      ),
      child: CustomPaint(
        painter: _ChartPainter(dataPoints: dataPoints),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({required this.dataPoints});

  final List<double> dataPoints;

  @override
  void paint(Canvas canvas, Size size) {
    if (dataPoints.isEmpty) return;

    final paint = Paint()
      ..color = AppColors.limeLight
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [AppColors.limeLight.withValues(alpha: 0.3), AppColors.limeLight.withValues(alpha: 0.0)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..style = PaintingStyle.fill;

    final maxVal = dataPoints.reduce((a, b) => a > b ? a : b) * 1.2;
    final minVal = 0.0;
    final range = maxVal - minVal;

    final path = Path();
    final fillPath = Path();

    final dx = size.width / (dataPoints.length - 1 > 0 ? dataPoints.length - 1 : 1);

    for (int i = 0; i < dataPoints.length; i++) {
      final x = i * dx;
      final y = size.height - ((dataPoints[i] - minVal) / (range == 0 ? 1 : range) * size.height);

      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }

    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(path, paint);

    // Draw points
    final pointPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    final pointBorderPaint = Paint()
      ..color = AppColors.darkCard
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < dataPoints.length; i++) {
      final x = i * dx;
      final y = size.height - ((dataPoints[i] - minVal) / (range == 0 ? 1 : range) * size.height);
      canvas.drawCircle(Offset(x, y), 5, pointBorderPaint);
      canvas.drawCircle(Offset(x, y), 4, pointPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter oldDelegate) => oldDelegate.dataPoints != dataPoints;
}
