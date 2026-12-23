import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:priobike/drive/route.dart';

const _start = [10.0, 53.0];
const _junction = [10.0, 53.001];
const _turn = [10.0, 53.002];
const _after = [10.001, 53.002];
const _end = [10.002, 53.002];

Map _lane(bool valid, List<String> marks) => {
  'valid': valid,
  'indications': marks,
};

Map _lanes(List<double> at, List lanes) => {
  'location': at,
  'lanes': lanes,
  // Northbound on a divided road. Only the maneuver directs us right.
  'in': 2,
  'out': 0,
  'bearings': [0, 90, 180],
  'entry': [true, true, false],
};

DriveRoute _route({
  List before = const [],
  List after = const [],
  List points = const [_start, _junction, _turn, _after, _end],
  String modifier = 'right',
  String side = 'right',
}) => DriveRoute.fromOsrm({
  'code': 'Ok',
  'routes': [
    {
      'geometry': {'coordinates': points},
      'duration': 90,
      'legs': [
        {
          'steps': [
            {
              'maneuver': {'type': 'depart', 'location': points.first},
              'name': 'Startweg',
              'duration': 60,
              'intersections': before,
              'driving_side': side,
            },
            {
              'maneuver': {
                'type': 'turn',
                'modifier': modifier,
                'location': _turn,
              },
              'name': 'Neue Straße',
              'duration': 30,
              'intersections': after,
              'driving_side': side,
            },
          ],
        },
      ],
    },
  ],
});

void main() {
  test('Valhalla active and valid_indication narrow the permitted lanes', () {
    final route = _route(
      before: [
        _lanes(_junction, [
          _lane(true, ['straight'])
            ..['active'] = false
            ..['valid_indication'] = 'straight',
          _lane(true, ['straight', 'right'])
            ..['active'] = true
            ..['valid_indication'] = 'right',
        ]),
      ],
    );
    final lanes = route.progress(route.points.first).guidance!.lanes;
    expect(lanes.first.recommended, isNull);
    expect(lanes.last.recommended, LaneArrow.right);
  });

  test(
    'explicit branch works without bearings but a closed exit is ignored',
    () {
      final guide = _route(
        before: [
          {
            'location': _junction,
            'lanes': [
              _lane(true, ['straight', 'left'])
                ..['valid_indication'] = 'straight',
            ],
          },
        ],
        after: [
          _lanes(_turn, [
            _lane(true, ['right']),
          ])..['entry'] = [false, true, true],
        ],
      );
      expect(guide.projectionLanes, hasLength(1));
      expect(
        guide.progress(guide.points.first).guidance!.lanes.single.recommended,
        LaneArrow.straight,
      );
      expect(guide.progress(guide.points[1]).guidance, isNull);
    },
  );

  test('two junctions on one approach have different recommended branches', () {
    final marks = [
      _lane(false, ['left']),
      _lane(true, ['straight', 'right']),
    ];
    final route = _route(
      before: [_lanes(_junction, marks)],
      after: [_lanes(_turn, marks)],
    );
    final first = route.progress(route.points.first);
    expect(first.guidance!.meters, closeTo(first.turnMeters / 2, .02));
    expect(first.guidance!.seconds, closeTo(30, .01));
    expect(first.guidance!.lanes.first.recommended, isNull);
    expect(first.guidance!.lanes.last.wire, [0, 'straight', 'right']);
    expect(first.instruction, 'Rechts abbiegen · Neue Straße');

    final turn = route.progress(route.points[1]);
    expect(turn.guidance!.meters, turn.turnMeters);
    expect(turn.guidance!.lanes.last.wire, [1, 'straight', 'right']);
    expect(route.progress(route.points[2]).guidance, isNull);
    expect(route.progress(route.points[1]).guidance, isNull);
    expect(route.projectionLanes, hasLength(2));
  });

  test('lane arrows remain visible up to a turn beside the destination', () {
    final route = _route(
      points: const [
        _start,
        _junction,
        _turn,
        [10.0001, 53.002],
      ],
      after: [
        _lanes(_turn, [
          _lane(false, ['straight']),
          _lane(true, ['right']),
        ]),
      ],
    );
    final approach = route.progress(const LatLng(53.00191, 10));
    expect(approach.meters, lessThan(20));
    expect(approach.atDestination, isFalse);
    expect(approach.guidance?.lanes.last.recommended, LaneArrow.right);
    final after = route.progress(route.points[2]);
    expect(after.atDestination, isTrue);
    expect(after.guidance, isNull);
  });

  test('maneuver modifier does not leak into intermediate crossings', () {
    final route = _route(
      after: [
        _lanes(_after, [
          _lane(true, ['left', 'straight']),
          _lane(false, ['right']),
        ]),
      ],
    );
    // Cannot show markings on the road we have not entered yet.
    expect(route.progress(route.points.first).guidance, isNull);
    final next = route.progress(route.points[2]);
    expect(next.type, 'arrive');
    expect(next.guidance!.lanes.first.recommended, LaneArrow.straight);
    expect(route.progress(route.points[3]).guidance, isNull);
  });

  test('uses the in/out bearings and preserves unmarked slots', () {
    final crossing = _lanes(_junction, [
      _lane(true, ['none']),
      _lane(true, ['straight', 'right']),
      _lane(false, ['none']),
    ])..['out'] = 1;
    final route = _route(before: [crossing]);
    final lanes = route.progress(route.points.first).guidance!.lanes;
    expect(lanes.map((lane) => lane.wire), [
      [0, 'none'],
      [1, 'straight', 'right'],
      [-1, 'none'],
    ]);
  });

  test('respects driving side and every supported type of turn', () {
    for (final (word, side, expected) in [
      ('slight left', 'right', LaneArrow.slightLeft),
      ('sharp left', 'right', LaneArrow.sharpLeft),
      ('slight right', 'right', LaneArrow.slightRight),
      ('sharp right', 'right', LaneArrow.sharpRight),
      ('uturn', 'left', LaneArrow.uRight),
      ('uturn', 'right', LaneArrow.uLeft),
    ]) {
      final route = _route(
        modifier: word,
        side: side,
        after: [
          _lanes(_turn, [
            _lane(true, ['straight', word]),
            _lane(false, ['right']),
          ]),
        ],
      );
      final lanes = route.progress(route.points.first).guidance!.lanes;
      expect(lanes.first.recommended, expected);
    }
  });

  test('distance gate, GPS loss and off-route do not consume lane groups', () {
    final route = _route(
      points: const [
        [10.0, 52.99],
        _start,
        _junction,
        _turn,
        _end,
      ],
      before: [
        _lanes(_junction, [
          _lane(true, ['straight']),
        ]),
      ],
    );
    expect(route.progress(route.points.first).guidance, isNull);
    expect(route.progress(const LatLng(53.001, 10.01)).guidance, isNull);
    expect(route.progress(route.points[1]).guidance, isNotNull);
  });

  test(
    'repeated coordinates keep independent choices, including split turns',
    () {
      const detour = [10.0002, 53.0012];
      final route = _route(
        points: const [_start, _junction, detour, _junction, _turn, _end],
        before: [
          _lanes(_junction, [
            _lane(true, ['straight']),
          ]),
          _lanes(_junction, [
            _lane(false, ['straight']),
            _lane(true, ['right']),
          ]),
        ],
      );
      final first = route.progress(route.points.first);
      expect(first.guidance!.lanes.single.recommended, LaneArrow.straight);
      final second = route.progress(route.points[1]);
      expect(second.guidance!.lanes.last.recommended, LaneArrow.right);
      expect(second.guidance!.meters, inExclusiveRange(20, 100));
    },
  );

  test('bad lane data never shifts lanes or breaks the ordinary maneuver', () {
    final valid = _lane(true, ['straight']);
    for (final data in [
      _lanes(_junction, []),
      _lanes(_junction, [valid, null]),
      _lanes(_junction, [
        _lane(true, ['left'])..['valid_indication'] = 'right',
      ]),
      _lanes(_junction, [
        _lane(false, ['left'])..['active'] = true,
        valid,
      ]),
      _lanes(_junction, [
        _lane(true, ['straight'])..['active'] = false,
      ]),
      _lanes(_junction, [
        _lane(false, ['straight']),
      ]),
      _lanes(_junction, [
        _lane(true, ['none']),
      ]),
      _lanes(_junction, [
        valid,
        _lane(false, ['bus']),
      ]),
      _lanes(_junction, [
        valid,
        _lane(false, ['straight', 'none']),
      ]),
      _lanes(_junction, [
        valid,
        _lane(false, ['left', 'left']),
      ]),
      _lanes(_junction, [
        {
          'valid': 1,
          'indications': ['left'],
        },
        valid,
      ]),
      _lanes(_junction, [valid])..['out'] = 9,
      _lanes(_junction, [valid])..['entry'] = [false, true, true],
      _lanes(_junction, [valid])..['bearings'] = [double.nan, 90, 180],
      _lanes([10.000001, 53.001], [valid]),
      _lanes(_after, [valid]), // Not on the step.
    ]) {
      final route = _route(before: [data]);
      final p = route.progress(route.points.first);
      expect(p.guidance, isNull, reason: data.toString());
      expect(p.instruction, 'Rechts abbiegen · Neue Straße');
    }
  });

  test('a malformed declared bearing cannot be hidden by a turn modifier', () {
    final guide = _route(
      after: [
        _lanes(_turn, [
          _lane(true, ['right']),
        ])..['bearings'] = [90, 45, 600],
      ],
    );
    final path = guide.progress(guide.points.first);
    expect(path.instruction, 'Rechts abbiegen · Neue Straße');
    expect(path.guidance, isNull);
  });
}
