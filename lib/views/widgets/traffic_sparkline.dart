import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../../models/architecture_models.dart';
import '../../theme/macos_theme.dart';

class TrafficSparkline extends StatelessWidget {
  const TrafficSparkline({
    super.key,
    required this.samples,
    required this.height,
  });

  final List<TrafficSample> samples;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _SparklinePainter(samples: samples),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({required this.samples});

  final List<TrafficSample> samples;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint gridPaint = Paint()
      ..color = MacDesktopPalette.border.withValues(alpha: 0.55)
      ..strokeWidth = 1;

    for (int i = 1; i <= 3; i++) {
      final double y = (size.height / 4) * i;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (samples.length < 2) return;

    double maxVal = 500;
    for (final TrafficSample s in samples) {
      maxVal = math.max(maxVal, math.max(s.rxKbps, s.txKbps) * 1.18);
    }

    _drawSeries(
      canvas: canvas,
      size: size,
      values: samples.map((e) => e.rxKbps).toList(growable: false),
      maxVal: maxVal,
      color: MacDesktopPalette.accentBlue,
      fillAlpha: 0.22,
    );

    _drawSeries(
      canvas: canvas,
      size: size,
      values: samples.map((e) => e.txKbps).toList(growable: false),
      maxVal: maxVal,
      color: MacDesktopPalette.emerald,
      fillAlpha: 0.10,
    );
  }

  void _drawSeries({
    required Canvas canvas,
    required Size size,
    required List<double> values,
    required double maxVal,
    required Color color,
    required double fillAlpha,
  }) {
    final double stepX = size.width / (values.length - 1);
    final Path linePath = Path();
    final Path fillPath = Path();

    for (int i = 0; i < values.length; i++) {
      final double x = i * stepX;
      final double normalized = (values[i] / maxVal).clamp(0.0, 1.0);
      final double y = size.height - (normalized * (size.height - 6)) - 2;
      if (i == 0) {
        linePath.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        final double prevX = (i - 1) * stepX;
        final double prevNorm = (values[i - 1] / maxVal).clamp(0.0, 1.0);
        final double prevY =
            size.height - (prevNorm * (size.height - 6)) - 2;
        final double midX = (prevX + x) / 2;
        linePath.cubicTo(midX, prevY, midX, y, x, y);
        fillPath.cubicTo(midX, prevY, midX, y, x, y);
      }
    }

    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    final Paint fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: fillAlpha),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Offset.zero & size);

    final Paint strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(linePath, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) {
    return oldDelegate.samples != samples;
  }
}

String formatThroughput(double kbps) {
  if (kbps <= 0.1) return '0.0 KB/s';
  if (kbps >= 1024) {
    return '${(kbps / 1024).toStringAsFixed(2)} MB/s';
  }
  return '${kbps.toStringAsFixed(0)} KB/s';
}
