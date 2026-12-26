import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/solar_glare.dart';
import 'roadwork_fixture.dart';

void main() {
  final evening = DateTime.utc(2026, 3, 20, 16, 30);
  final west = workRoute(lat: [53.55, 53.55], longitudes: [10.01, 9.99]);
  final east = workRoute(lat: [53.55, 53.55], longitudes: [9.99, 10.01]);
  test('westbound evening, opposite direction, darkness and clouds', () {
    final path = solarPath(west, evening, null, []);
    expect(glareWindows(path, null), isNotEmpty);
    expect(glareWindows(path, null, lightAt: (_) => 400).first.dim, isTrue);
    expect(glareWindows(path, null, lightAt: (_) => 10000).first.dim, isFalse);
    expect(glareWindows(solarPath(east, evening, null, []), null), isEmpty);
    expect(
      solarPath(west, evening.add(const Duration(hours: 4)), null, []),
      isEmpty,
    );
    expect(glareWindows(path, null, cloudAt: (_) => 1), isEmpty);
    expect(glareWindows(path.take(1).toList(), null), isEmpty);
  });
  test('tunnel exit, parallel roofs and bridge deck', () {
    final path = solarPath(west, evening, null, [
      (start: 0.0, end: 500.0, kind: 'tunnel', name: ''),
    ]);
    expect(path.first.along, greaterThan(500));
    Float64List shadows(int count) => Float64List.fromList([
      for (var i = 0; i < count; i++) ...[0.0, 0.0, 45.0],
    ]);
    expect(glareWindows(path, shadows(path.length)).first.shade, isTrue);
    final bridge = solarPath(west, evening, null, [
      (start: 0.0, end: 2000.0, kind: 'bridge', name: ''),
    ]);
    expect(glareWindows(bridge, shadows(bridge.length)).first.shade, isFalse);
    expect(glareWindows(bridge, null).first.uncertain, isTrue);
  });
  test('road inclination enters the viewing vector', () {
    const sun = (elevation: 10.0, azimuth: 270.0);
    expect(eyeAngle(270, 10, sun), closeTo(0, .001));
    expect(eyeAngle(270, -10, sun), closeTo(20, .001));
    expect(eyeAngle(90, -10, sun), closeTo(180, .001));
  });
}
