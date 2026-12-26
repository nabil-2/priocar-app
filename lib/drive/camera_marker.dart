import 'package:flutter/material.dart';

/// The same warning triangle used on the map, in the distance row and in settings.
class CameraMarker extends CustomPainter {
  const CameraMarker(this.mobile);

  final bool mobile;

  static final _triangle = Path()
    ..moveTo(24, 48)
    ..lineTo(3.4, 12.32)
    ..quadraticBezierTo(1.5, 9.03, 5.3, 9.03)
    ..lineTo(42.7, 9.03)
    ..quadraticBezierTo(46.5, 9.03, 44.6, 12.32)
    ..close();
  static final _star = Path()
    ..moveTo(39.5, 2.2)
    ..cubicTo(40.4, 6.95, 41.7, 8.3, 46.1, 9.3)
    ..cubicTo(41.7, 10.3, 40.4, 11.65, 39.5, 16.4)
    ..cubicTo(38.6, 11.65, 37.3, 10.3, 32.9, 9.3)
    ..cubicTo(37.3, 8.3, 38.6, 6.95, 39.5, 2.2)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final red = Paint()
      ..color = mobile ? const Color(0xfff1372b) : const Color(0xffe52234);
    final white = Paint()..color = Colors.white;
    canvas.save();
    canvas.scale(size.shortestSide / 48);
    canvas.drawPath(_triangle, white);
    canvas.save();
    // Inset about 1.76 on all sides about the triangle’s centroid.
    canvas.translate(3.24, 2.98);
    canvas.scale(.865);
    canvas.drawPath(_triangle, red);
    canvas.restore();
    canvas.drawPath(
      _star,
      red
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 3.2,
    );
    canvas.drawPath(_star, white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(CameraMarker oldDelegate) => oldDelegate.mobile != mobile;
}
