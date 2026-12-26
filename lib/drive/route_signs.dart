import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng, Distance;

import 'bus_lanes.dart' show streetKey;
import 'drive.dart';
import 'map.dart' show meters;
import 'route.dart';
import 'route_check.dart';
import 'route_passage.dart';
import 'street_data.dart';
import 'traffic_match.dart';

typedef RoadSign = ({
  String post,
  String street,
  String number,
  String text,
  String reading,
  double azimuth,
  LatLng point,
  DateTime captured,
  int order,
});
typedef SignGroup = ({List<RoadSign> signs, double along, double weight});

StreetData<RoadSign> readSigns(Uint8List bytes, DateTime now) =>
    StreetData.read(bytes, now, 'verkehrszeichen', (row) {
      final point = row.location,
          post = row.field('aufstell_id'),
          number = row.field('vz_nr');
      final angle = double.tryParse(row.field('azimut'));
      final date = row.field('erfassungsdatum');
      final captured = DateTime.tryParse('${date}T00:00:00Z');
      final order = int.tryParse(row.field('sortierung'));
      final text = row.field('variabler_text');
      if (point == null ||
          post.isEmpty ||
          number.isEmpty ||
          number.length > 40 ||
          order == null ||
          order < 1 ||
          angle == null ||
          !(angle >= 0 && angle <= 360) ||
          captured == null ||
          !captured.toIso8601String().startsWith(date) ||
          captured.isAfter(now) ||
          text.length > 140) {
        return null;
      }
      return (
        post: post,
        street: row.field('strassenname'),
        number: number,
        text: text,
        reading: row.field('lesbarkeit'),
        azimuth: angle,
        point: point,
        captured: captured,
        order: order,
      );
    }, limit: 300);

/// Hamburg's azimuth follows the reader's direction for longitudinal signs.
/// A 2026-12-26 one-way street cross-check found 267 mostly facing against
/// traffic and 274 mostly with it. Never infer longitudinal use for "quer".
List<SignGroup> signGroups(
  DriveRoute route,
  List<RoadSign> rows,
  DateTime now,
  List<RoadCrossing> levels,
) {
  final posts = <String, List<RoadSign>>{};
  for (final row in rows) {
    (posts[row.post] ??= []).add(row);
  }
  final result = <SignGroup>[];
  final steps = route.projectionSteps;
  for (final group in posts.values) {
    group.sort((a, b) => a.order.compareTo(b.order));
    final first = group.first;
    if (!const [
          'in Stationsrichtung',
          'gegen Stationsrichtung',
        ].contains(first.reading) ||
        RegExp(r'^10[0-9][0-9]').hasMatch(first.number) ||
        group.indexed.any(
          (e) =>
              e.$2.order != e.$1 + 1 ||
              e.$2.street != first.street ||
              e.$2.reading != first.reading ||
              const Distance()(first.point, e.$2.point) > 3 ||
              ((first.azimuth - e.$2.azimuth + 180) % 360 - 180).abs() > 10,
        )) {
      continue;
    }
    final hit = projectRoad(route, first.point, 0, route.totalMeters);
    if (hit.error > 16 ||
        hit.offset < 8 ||
        hit.offset + 8 > route.totalMeters ||
        levels.any((c) => c.start <= hit.offset && c.end >= hit.offset)) {
      continue;
    }
    final step = steps
        .where((s) => (s.first as double) <= hit.offset)
        .lastOrNull;
    if (step == null ||
        first.street.isEmpty ||
        streetKey(step[2] as String) != streetKey(first.street)) {
      continue;
    }
    final a = route.positionAt(hit.offset - 8),
        b = route.positionAt(hit.offset + 8);
    final heading = bearingOf(a, b);
    final delta = ((first.azimuth - heading + 180) % 360 - 180).abs();
    if (delta > 32) continue;
    final side =
        ((first.point.longitude - a.longitude) * (b.latitude - a.latitude) -
                (first.point.latitude - a.latitude) *
                    (b.longitude - a.longitude)) >=
            0
        ? 1.0
        : .67;
    final age = now.difference(group.first.captured).inDays / 365;
    final weight =
        math.exp(
          -hit.error * hit.error / 128 +
              4 * (math.cos(delta * math.pi / 180) - 1),
        ) *
        side /
        (1 + age / 5);
    if (weight >= .08) {
      result.add((signs: group, along: hit.offset, weight: weight));
    }
  }
  return result..sort((a, b) => a.along.compareTo(b.along));
}

Uri signUrl(LatLng center) {
  final x = (center.longitude * 500).round() / 500,
      y = (center.latitude * 1000).round() / 1000;
  String d(double n) => n.toStringAsFixed(4);
  return streetUrl(
    'wfs_verkehrszeichen',
    'verkehrszeichen',
    count: 300,
    bbox: '${d(x - .002)},${d(y - .0015)},${d(x + .002)},${d(y + .0015)}',
  );
}

typedef SignResult = ({DateTime stamp, bool partial, List<SignGroup> groups});
Future<SignResult> _match(
  Uint8List bytes,
  DriveRoute route,
  List<RoadCrossing> crossings,
  DateTime now,
) => Isolate.run(() {
  final data = readSigns(bytes, now);
  return (
    stamp: data.stamp,
    partial: data.partial,
    groups: signGroups(route, data.rows, now, crossings),
  );
});

class SignPreview extends StatefulWidget {
  const SignPreview(this.drive, this.route, {super.key});
  final Drive drive;
  final DriveRoute route;
  @override
  State<SignPreview> createState() => _SignPreviewState();
}

class _SignPreviewState extends State<SignPreview> {
  int index = 0;
  late final List<double> samples = [
    for (
      var m = math.min(widget.route.totalMeters / 2, 125.0);
      m < widget.route.totalMeters;
      m += 220
    )
      if (_inside(widget.route.positionAt(m))) m,
  ];
  bool _inside(LatLng p) =>
      p.latitude > 53.39 &&
      p.latitude < 53.75 &&
      p.longitude > 9.7 &&
      p.longitude < 10.33;
  @override
  Widget build(BuildContext context) {
    if (samples.isEmpty) return const SizedBox.shrink();
    final drive = widget.drive, route = widget.route;
    final offset = samples[index], point = route.positionAt(offset);
    final name =
        route.projectionSteps
                .where((s) => (s.first as double) <= offset)
                .lastOrNull?[2]
            as String?;
    final color = Theme.of(context).colorScheme.primary;
    return RouteCheck<SignResult>(
      selection: index,
      drive: drive,
      route: route,
      icon: Icons.signpost_outlined,
      title: 'Verkehrszeichen in Hamburg',
      disclosure:
          'Bestand im Kartenausschnitt bei ${meters(offset)}. Beim Abruf erhält Hamburg einen gerundeten Kartenausschnitt von etwa 265 × 335 m. Die Erfassung kann Jahre zurückliegen. Keine aktuelle Geschwindigkeitsvorgabe. $hamburgCredit',
      controls: Column(
        children: [
          if (name != null && name.isNotEmpty) Text(name),
          SizedBox(
            height: 100,
            width: double.infinity,
            child: CustomPaint(
              painter: _MapSlice(route, offset, const [], color),
            ),
          ),
          if (samples.length > 1)
            Slider(
              value: index.toDouble(),
              min: 0,
              max: samples.length - 1.0,
              divisions: math.min(samples.length - 1, 200),
              semanticFormatterCallback: (n) => meters(samples[n.round()]),
              onChanged: (v) => setState(() => index = v.round()),
            ),
        ],
      ),
      query: (http.Client client) async {
        final bytes = await publicBytes(
          client,
          signUrl(point),
          limit: 1024 * 1024,
        );
        return _match(bytes, route, drive.routing.crossings(route), drive.now);
      },
      describe: (data, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Abruf ${hamburgTimeLabel(data.stamp)} Uhr${data.partial ? " · unvollständig" : ""}',
          ),
          if (data.groups.isEmpty)
            const Text('Keine eindeutige Zuordnung in Fahrtrichtung.'),
          if (data.groups.isNotEmpty)
            SizedBox(
              height: 132,
              width: double.infinity,
              child: CustomPaint(
                painter: _MapSlice(
                  route,
                  offset,
                  data.groups.take(6).toList(),
                  color,
                ),
              ),
            ),
          for (final group in data.groups.take(6))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${group.signs.first.street} · ${meters(group.along)} · Richtung passt möglicherweise',
              ),
              subtitle: Text(
                [
                  for (final s in group.signs)
                    'Zeichen ${s.number}${s.text.isEmpty ? "" : " · ${s.text}"} · erfasst ${s.captured.day}.${s.captured.month}.${s.captured.year}',
                  if (group.signs.length > 1)
                    'Zusatzbedingungen vor Ort prüfen.',
                ].join('\n'),
              ),
            ),
        ],
      ),
    );
  }
}

/// North up. Show only the local guidance line, never any extra tile requests.
class _MapSlice extends CustomPainter {
  const _MapSlice(this.route, this.offset, this.groups, this.color);
  final DriveRoute route;
  final double offset;
  final List<SignGroup> groups;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = route.positionAt(offset);
    final scale = math.min(size.width / 440, size.height / 390);
    Offset point(LatLng p) => Offset(
      size.width / 2 + (p.longitude - center.longitude) * 66000 * scale,
      size.height / 2 - (p.latitude - center.latitude) * 111320 * scale,
    );
    final path = Path();
    final start = math.max(0.0, offset - 300);
    final end = math.min(route.totalMeters, offset + 300);
    for (var s = start; s <= end; s += 5) {
      final p = point(route.positionAt(s));
      if (s == start) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    final paint = Paint()..color = color;
    canvas.drawCircle(point(center), 6, paint);
    for (final group in groups) {
      final pos = point(group.signs.first.point);
      canvas.drawCircle(pos, 6, Paint()..color = Colors.white);
      canvas.drawCircle(pos, 5, Paint()..color = Colors.deepOrange);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MapSlice old) =>
      route != old.route ||
      offset != old.offset ||
      groups != old.groups ||
      color != old.color;
}
