part of 'route.dart';

/// The arrows painted on a lane, independent of the next spoken maneuver.
enum LaneArrow {
  none('ohne Pfeil', 0),
  straight('geradeaus', 0),
  slightLeft('leicht links', -45),
  slightRight('leicht rechts', 45),
  left('links', -90),
  right('rechts', 90),
  sharpLeft('scharf links', -135),
  sharpRight('scharf rechts', 135),
  uLeft('links wenden', -180),
  uRight('rechts wenden', 180);

  const LaneArrow(this.label, this.degrees);
  final String label;
  final int degrees;

  static LaneArrow? _read(Object? word, Object? side) => switch (word) {
    'none' => none,
    'straight' => straight,
    'slight left' => slightLeft,
    'slight right' => slightRight,
    'left' => left,
    'right' => right,
    'sharp left' => sharpLeft,
    'sharp right' => sharpRight,
    'uturn' when side == 'right' => uLeft,
    'uturn' when side == 'left' => uRight,
    _ => null,
  };
}

class TurnLane {
  const TurnLane(this.arrows, this.recommended);

  final List<LaneArrow> arrows;
  final LaneArrow? recommended;

  List<Object> get wire => [
    recommended == null ? -1 : arrows.indexOf(recommended!),
    for (final arrow in arrows) arrow.name,
  ];
}

class LaneGuidance {
  const LaneGuidance(this.meters, this.lanes, {this.seconds});
  final double meters;
  final List<TurnLane> lanes;
  final double? seconds;
}

typedef _LanePoint = ({double at, List<TurnLane> lanes});

void _collectLanes(
  List<_LanePoint> result,
  Map step,
  Map maneuver,
  List<LatLng> points,
  List<double> offsets,
  int start,
  int end,
) {
  final junctions = (step['intersections'] as List).whereType<Map>();
  if (!junctions.any((i) => i['lanes'] is List)) return;

  // Anchor to exact vertices in travel order, even if a loop passes through
  // the same location twice. Never snap to a nearby parallel road.
  var cursor = start;
  for (final junction in junctions) {
    final point = _point(junction['location']);
    if (point == null) continue;
    var at = cursor;
    while (at < end && points[at] != point) {
      at++;
    }
    if (at == end) continue;
    cursor = at + 1;
    final marks = junction['lanes'];
    if (marks is! List || marks.isEmpty || marks.length > 8) continue;
    final entry = junction['entry'];
    final out = junction['out'];
    if (entry != null &&
        (entry is! List ||
            out is! int ||
            out < 0 ||
            out >= entry.length ||
            entry[out] != true)) {
      continue;
    }
    final side = step['driving_side'];
    // A turn across a divided road may initially have a straight bearing.
    // Only the maneuver vertex inherits the turn's modifier.
    final branch = at == start && maneuver['type'] != 'depart'
        ? LaneArrow._read(maneuver['modifier'], side)
        : null;
    final measured = _junctionAngle(junction);
    // A provider can give the selected direction explicitly instead of
    // supplying approach bearings. Reject inconsistent data even if the
    // turn modifier alone would have selected a lane.
    if (measured == null && junction['bearings'] != null) continue;
    final angle = branch?.degrees.toDouble() ?? measured;
    final lanes = _readLanes(marks, side, angle, branch == null);
    if (lanes != null) result.add((at: offsets[at], lanes: lanes));
  }
}

double? _junctionAngle(Map junction) {
  final bearings = junction['bearings'];
  final from = junction['in'], to = junction['out'];
  if (bearings is! List ||
      from is! int ||
      to is! int ||
      from < 0 ||
      from >= bearings.length ||
      to < 0 ||
      to >= bearings.length) {
    return null;
  }
  final a = bearings[from], b = bearings[to];
  if (a is! num || b is! num || !(a >= 0 && a < 360 && b >= 0 && b < 360)) {
    return null;
  }
  // OSRM's incoming bearing points back to the road we came from.
  return ((b - a) % 360 - 180).toDouble();
}

List<TurnLane>? _readLanes(
  List marks,
  Object? side,
  double? angle,
  bool intermediate,
) {
  final result = <TurnLane>[];
  var anyMarking = false;
  final onlyValid =
      intermediate &&
      marks.whereType<Map>().where((lane) => lane['valid'] == true).length == 1;
  for (final lane in marks) {
    if (lane is! Map || lane['valid'] is! bool) return null;
    final active = lane['active'];
    if (active != null && active is! bool) return null;
    if (active == true && lane['valid'] != true) return null;
    final words = lane['indications'];
    if (words is! List || words.isEmpty || words.length > 4) return null;
    final arrows = <LaneArrow>[];
    for (final word in words) {
      final arrow = LaneArrow._read(word, side);
      // Dropping one malformed lane would shift the positions of every
      // lane to its right. Suppress this junction as a unit.
      if (arrow == null || arrows.contains(arrow)) return null;
      if (arrow == LaneArrow.none && words.length != 1) return null;
      if (arrow != LaneArrow.none) anyMarking = true;
      arrows.add(arrow);
    }
    LaneArrow? recommended;
    if (lane['valid'] == true && active != false) {
      // Valhalla's OSRM output distinguishes a usable lane from one that
      // sets up the next maneuver and can specify the exact usable branch.
      final indication = lane['valid_indication'];
      if (indication != null) {
        recommended = LaneArrow._read(indication, side);
        if (recommended == null || !arrows.contains(recommended)) return null;
      } else if (angle == null) {
        return null;
      } else if (arrows.length == 1 &&
          (arrows.first == LaneArrow.none || onlyValid && angle.abs() <= 20)) {
        // The turning lane can start at the straight crossing immediately
        // before a divided junction. A 'none' slot remains unmarked.
        recommended = arrows.first;
      } else {
        // Adjacent arrow shapes are 45° apart. Never point across a turn.
        var closest = double.infinity;
        for (final arrow in arrows) {
          final delta = _wrap(arrow.degrees - angle).abs();
          if (delta > 45) continue;
          if (delta < closest) {
            closest = delta;
            recommended = arrow;
          } else if (delta == closest) {
            recommended = null;
          }
        }
      }
    }
    result.add(TurnLane(List.unmodifiable(arrows), recommended));
  }
  if (!anyMarking || !result.any((lane) => lane.recommended != null)) {
    return null;
  }
  return List.unmodifiable(result);
}
