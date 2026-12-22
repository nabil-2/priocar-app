part of 'maneuver.dart';

/// The turn stays visible when the next lane choice precedes that turn.
class _LaneStrip extends StatelessWidget {
  const _LaneStrip(
    this.guide, {
    required this.intermediate,
    required this.compact,
  });

  final LaneGuidance guide;
  final bool intermediate, compact;

  @override
  Widget build(BuildContext context) {
    final lanes = guide.lanes;
    final distance = meters(guide.meters);
    final height = compact ? 35.0 : 42.0;
    final description = [
      for (final (index, lane) in lanes.indexed)
        'Spur ${index + 1} ${lane.arrows.map((a) => a.label).join(" oder ")}'
            '${lane.recommended == null
                ? ""
                : lane.recommended == LaneArrow.none
                ? ", empfohlen"
                : ", empfohlen ${lane.recommended!.label}"}',
    ].join('. ');
    return Semantics(
      label: 'Spurwahl in $distance, von links. $description',
      excludeSemantics: true,
      child: ColoredBox(
        color: const Color(0xff004a3c),
        child: SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (_, box) {
              final labelWidth = intermediate
                  ? (box.maxWidth - 32 * lanes.length).clamp(54.0, 112.0)
                  : 0.0;
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (intermediate)
                    SizedBox(
                      width: labelWidth,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            labelWidth >= 98 ? 'Spuren · $distance' : distance,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Flexible(
                    child: CustomPaint(
                      size: Size(height * 1.15 * lanes.length, height),
                      painter: _LanePainter(lanes),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LanePainter extends CustomPainter {
  const _LanePainter(this.lanes);
  final List<TurnLane> lanes;

  @override
  bool shouldRepaint(_LanePainter oldDelegate) => oldDelegate.lanes != lanes;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width / lanes.length;
    final fill = Paint()..color = const Color(0xffbcffe5);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    for (final (index, lane) in lanes.indexed) {
      final marked = lane.recommended;
      final x = index * width;
      if (marked != null) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x + 1.5, 3, width - 3, size.height - 6),
            const Radius.circular(7),
          ),
          fill,
        );
      }
      final left = lane.arrows.any((a) => a.degrees < 0);
      final right = lane.arrows.any((a) => a.degrees > 0);
      canvas.save();
      canvas.translate(x + width * .5, 0);
      canvas.scale(width / 40, size.height / 36);
      canvas.translate(
        left == right
            ? 0
            : left
            ? 5
            : -5,
        0,
      );
      // Paint the recommended branch last so it owns the shared stem.
      void draw(LaneArrow arrow) {
        line
          ..strokeWidth = arrow == marked ? 3 : 2.3
          ..color = arrow == marked
              ? const Color(0xff003d32)
              : marked == null
              ? const Color(0xffa4c4bd)
              : const Color(0xff72988c);
        _arrow(canvas, arrow, line);
      }

      for (final arrow in lane.arrows) {
        if (arrow != marked) draw(arrow);
      }
      if (marked != null) draw(marked);
      canvas.restore();
    }
  }

  static void _arrow(Canvas canvas, LaneArrow arrow, Paint paint) {
    if (arrow == LaneArrow.none) {
      for (final dy in [10.0, 17.0, 24.0]) {
        canvas.drawLine(Offset(0, dy), Offset(0, dy + 2), paint);
      }
      return;
    }
    canvas.save();
    if (arrow.degrees < 0) canvas.scale(-1, 1);
    final path = Path()..moveTo(0, 28);
    void tip(double x, double y, double dx, double dy) {
      path
        ..lineTo(x, y)
        ..moveTo(x - dx + dy, y - dy - dx)
        ..lineTo(x, y)
        ..lineTo(x - dx - dy, y - dy + dx);
    }

    switch (arrow.degrees.abs()) {
      case 0:
        tip(0, 7, 0, -5);
      case 45:
        path.lineTo(0, 22);
        tip(13.5, 8.5, 3.4, -3.4);
      case 90:
        path
          ..lineTo(0, 22)
          ..quadraticBezierTo(0, 16, 6, 16);
        tip(14, 16, 5, 0);
      case 135:
        path
          ..lineTo(0, 14)
          ..quadraticBezierTo(0, 8, 5, 13);
        tip(12, 20, 3.4, 3.4);
      case 180:
        path
          ..lineTo(0, 14)
          ..cubicTo(0, 6, 11, 6, 11, 14);
        tip(11, 23, 0, 4.5);
    }
    canvas.drawPath(path, paint);
    canvas.restore();
  }
}
