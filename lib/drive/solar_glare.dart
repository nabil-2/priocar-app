import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng, Distance;

import 'drive.dart';
import 'map.dart' show meters;
import 'route.dart';
import 'route_check.dart';
import 'route_passage.dart';
import 'solar_position.dart';
import 'traffic_match.dart';

typedef GlarePoint = ({
  LatLng point,
  double along,
  DateTime at,
  Sun sun,
  double heading,
  bool bridge,
});
typedef GlareWindow = ({
  GlarePoint start,
  GlarePoint end,
  bool uncertain,
  bool shade,
  bool dim,
});

double eyeAngle(double direction, double grade, Sun sun) {
  const rad = math.pi / 180;
  final dh = (direction - sun.azimuth) * rad;
  final dot =
      math.cos(dh) * math.cos(grade * rad) * math.cos(sun.elevation * rad) +
      math.sin(grade * rad) * math.sin(sun.elevation * rad);
  return math.acos(dot.clamp(-1, 1)) / rad;
}

List<GlarePoint> solarPath(
  DriveRoute route,
  DateTime start,
  RouteTraffic? info,
  List<RoadCrossing> levels,
) {
  final points = <GlarePoint>[];
  for (var s = 25.0; s < math.min(75000, route.totalMeters); s += 50) {
    final at = routeArrival(route, s, start, info);
    if (at == null) break;
    final p = route.positionAt(s), sun = solarPosition(p, at);
    if (sun.elevation <= 0 || sun.elevation > 18) continue;
    bool inside(String kind) =>
        levels.any((l) => l.kind == kind && l.start <= s && l.end >= s);
    if (inside('tunnel') ||
        info?.tunnels.any((l) => l.start <= s && l.end >= s) == true) {
      continue;
    }
    final heading = bearingOf(
      route.positionAt(s - 20),
      route.positionAt(s + 20),
    );
    if (((sun.azimuth - heading + 180) % 360 - 180).abs() > 25) continue;
    points.add((
      point: p,
      along: s,
      at: at,
      sun: sun,
      heading: heading,
      bridge: inside('bridge'),
    ));
  }
  return points;
}

List<GlareWindow> glareWindows(
  List<GlarePoint> points,
  Float64List? samples, {
  double? Function(GlarePoint)? cloudAt,
  double? Function(GlarePoint)? lightAt,
}) {
  final windows = <GlareWindow>[];
  for (final (i, p) in points.indexed) {
    double? value(int k) {
      if (p.bridge || samples == null || samples.length != points.length * 3) {
        return null;
      }
      final v = samples[i * 3 + k];
      return v.isFinite ? v : null;
    }

    final slope = value(0), terrain = value(1), roof = value(2);
    final grade = slope != null && slope.abs() < 15 ? slope : null;
    final angle = eyeAngle(p.heading, grade ?? 0, p.sun);
    final clouds = cloudAt?.call(p);
    if (angle > 18 || clouds != null && clouds >= .95) continue;
    final shade =
        terrain != null && terrain > p.sun.elevation + 1 ||
        roof != null && roof > p.sun.elevation;
    final lux = lightAt?.call(p);
    final dim = lux != null && lux < 1000;
    final uncertain =
        dim ||
        grade == null ||
        clouds == null ||
        clouds > .6 ||
        terrain == null;
    final last = windows.lastOrNull;
    if (last != null && p.along - last.end.along <= 50) {
      windows[windows.length - 1] = (
        start: last.start,
        end: p,
        uncertain: last.uncertain || uncertain,
        shade: last.shade && shade,
        dim: last.dim || dim,
      );
    } else {
      windows.add((
        start: p,
        end: p,
        uncertain: uncertain,
        shade: shade,
        dim: dim,
      ));
    }
  }
  return windows..removeWhere((w) => w.end.along - w.start.along < 100);
}

Future<Float64List?> readHorizon(List<GlarePoint> points) async {
  if (points.isEmpty) return null;
  try {
    final args = Float64List.fromList([
      for (final p in points) ...[
        p.point.latitude,
        p.point.longitude,
        p.sun.azimuth,
        p.heading,
      ],
    ]);
    return await const MethodChannel('priocar/sun_obstacles')
        .invokeMethod<Float64List>('horizon', args)
        .timeout(const Duration(seconds: 4));
  } catch (_) {
    return null;
  }
}

Future<double?> recentLight() async {
  try {
    return await const MethodChannel(
      'priocar/sun_obstacles',
    ).invokeMethod<double>('light').timeout(const Duration(seconds: 2));
  } catch (_) {
    return null;
  }
}

class GlarePreview extends StatelessWidget {
  const GlarePreview(this.drive, this.route, {super.key});
  final Drive drive;
  final DriveRoute route;
  @override
  Widget build(BuildContext context) => RouteCheck<List<GlareWindow>>(
    drive: drive,
    route: route,
    title: 'Tief stehende Sonne',
    localOnly: true,
    icon: Icons.wb_twilight,
    disclosure:
        'Lokal für die Abfahrt jetzt, ohne zusätzliche Pausen, bis 75 km. Geometrischer Sonnenstand nach NOAA. Gelände und Dachpunkte sind lückenhaft. Nur mögliche Blendung.',
    query: (_) async {
      final now = drive.now;
      final points = solarPath(
        route,
        now,
        drive.routing.info(route),
        drive.routing.crossings(route),
      );
      final weather = drive.weather;
      final fix = drive.here;
      final near =
          !drive.demo &&
          drive.located &&
          fix != null &&
          points.isNotEmpty &&
          const Distance()(fix, route.positionAt(0)) < 100 &&
          points.first.at.difference(now).inSeconds < 60;
      final light = near ? recentLight() : null;
      final horizon = await readHorizon(points);
      final lux = await light;
      return glareWindows(
        points,
        horizon,
        lightAt: (p) => p.at.difference(now).inSeconds < 60 ? lux : null,
        cloudAt: (p) {
          if (weather == null ||
              (p.point.latitude - 53.6332).abs() > .15 ||
              (p.point.longitude - 9.9881).abs() > .24) {
            return null;
          }
          return weather.cloudFraction?.at(p.at);
        },
      );
    },
    describe: (windows, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (windows.isEmpty)
          const Text(
            'Kein längerer Abschnitt zugeordnet. Kurzzeitige Blendung bleibt möglich.',
          ),
        for (final w in windows.take(3))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Ab ${meters(w.start.along)} · ${hamburgTimeLabel(w.start.at)} Uhr',
            ),
            subtitle: Text(
              [
                'Sonne voraus · Höhe ${w.start.sun.elevation.toStringAsFixed(1).replaceAll(".", ",")}°',
                if (w.shade) 'Abschattung möglich' else 'Blendung möglich',
                if (w.dim) 'Am Start wenig Licht gemessen',
                if (w.uncertain) 'Sichtbedingungen unsicher',
              ].join(' · '),
            ),
          ),
      ],
    ),
  );
}
