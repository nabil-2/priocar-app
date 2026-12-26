import 'dart:async';
import 'dart:isolate';

import 'package:flutter/material.dart';

import 'design.dart';
import 'drive.dart';
import 'map.dart' show meters;
import 'road_catalog.dart';
import 'roadwork_match.dart';
import 'roadwork_time.dart';
import 'route.dart';
import 'route_check.dart';

String _time(DateTime instant) {
  final at = hamburgClock(instant);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(at.day)}.${two(at.month)}.${at.year} · ${two(at.hour)}:${two(at.minute)}';
}

class RoadworkPreview extends StatefulWidget {
  const RoadworkPreview(
    this.drive,
    this.routes,
    this.selected, {
    this.onCompare,
    this.onSelected,
    this.store = const RoadStore(),
    super.key,
  });
  final Drive drive;
  final RoadStore store;
  final List<DriveRoute> routes;
  final int selected;
  final VoidCallback? onCompare;
  final ValueChanged<int>? onSelected;

  @override
  State<RoadworkPreview> createState() => _RoadworkPreviewState();
}

class _RoadworkPreviewState extends State<RoadworkPreview> {
  DriveRoute get route => widget.routes[widget.selected];
  late final Timer timer;

  bool _enabled = false;

  void _policyChanged() {
    if (_enabled != (widget.drive.visible && widget.drive.routing.useCity)) {
      _refresh();
    }
  }

  void _refresh() {
    final drive = widget.drive;
    _enabled = drive.visible && drive.routing.useCity;
    if (_enabled) {
      drive.routing.refreshStreets(route);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.drive.addListener(_policyChanged);
    _refresh();
    // A custom start preview may have no GPS clock ticking.
    timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (ModalRoute.isCurrentOf(context) == false || !widget.drive.visible) {
        return;
      }
      _refresh();
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(RoadworkPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.drive != widget.drive) {
      oldWidget.drive.removeListener(_policyChanged);
      widget.drive.addListener(_policyChanged);
    }
    if (oldWidget.drive != widget.drive ||
        oldWidget.routes[oldWidget.selected] != route) {
      _refresh();
    }
  }

  @override
  void dispose() {
    widget.drive.removeListener(_policyChanged);
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.drive,
    builder: (context, _) {
      final drive = widget.drive, routing = drive.routing;
      final feed = routing.roadworks;
      if (drive.demo || !feed.inArea(route)) return const SizedBox.shrink();
      final data = feed.snapshot;
      const title = Text('Baustellen in Hamburg');
      final reason = route.offline
          ? 'Offline-Route'
          : !routing.useCity
          ? 'Abruf pausiert · Offene Verkehrsdaten'
          : feed.failed || data != null && !data.fresh(drive.now)
          ? 'Kein aktueller Datenstand'
          : data == null
          ? 'Meldungen werden geladen …'
          : route.seconds == null
          ? 'Durchfahrtszeit unbekannt'
          : null;
      if (reason != null || data == null) {
        if (route.offline ||
            !routing.useCity ||
            feed.failed ||
            data != null && !data.fresh(drive.now)) {
          return _local(reason ?? 'Daten fehlen');
        }
        return ListTile(title: title, subtitle: Text(reason ?? 'Daten fehlen'));
      }
      final traffic = routing.info(route);
      final notices = feed.notices(
        route,
        routing.crossings(route),
        traffic: traffic,
      );
      final first = notices.where((n) => !n.historical).firstOrNull;
      final summary = first != null
          ? '${first.match.street} · nach ${meters(first.ahead)} · ${first.kind} möglich'
          : notices.isNotEmpty
          ? 'Nur ältere oder undatierte Meldungen'
          : 'Keine Meldung zugeordnet · Lage offen';
      return ExpansionTile(
        key: ObjectKey(route),
        title: title,
        subtitle: Text(
          data.partial ? 'Daten unvollständig · $summary' : summary,
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          if (notices.isNotEmpty) ...[
            const Text(
              'Abfahrt jetzt ohne Pausen · Ortszeit Hamburg. Für die Durchfahrt nehmen wir ±2 Minuten an. Die Stadt meldet Punkte. Fahrbahn und Sperrung vor Ort prüfen.',
            ),
            for (final notice in notices)
              _details(
                context,
                notice,
                traffic == null
                    ? null
                    : '${traffic.source} · ${_time(traffic.updated)} Uhr',
              ),
            if (first != null && widget.onCompare != null)
              TextButton.icon(
                icon: const Icon(Icons.alt_route_rounded),
                label: const Text('Andere Routen prüfen'),
                onPressed: widget.onCompare,
              ),
            if (first != null && widget.onSelected != null)
              for (var i = 0; i < widget.routes.length; i++)
                if (i != widget.selected)
                  TextButton.icon(
                    icon: const Icon(Icons.alt_route_rounded),
                    label: Text('Route ${i + 1} prüfen'),
                    onPressed: () => widget.onSelected!(i),
                  ),
          ],
          const Divider(),
          Text(
            'WFS Baustellen Hamburg · Stand ${_time(data.stamp)} Uhr\n'
            'Abruf ${_time(data.received)} Uhr\n'
            'Freie und Hansestadt Hamburg, Behörde für Verkehr und Mobilitätswende · DL-DE BY 2.0',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      );
    },
  );

  Widget _local(String reason) {
    final drive = widget.drive;
    final path = route;
    return RouteCheck<({RoadCatalog? catalog, List<RoadworkMatch> matches})>(
      drive: drive,
      route: path,
      localOnly: true,
      icon: Icons.construction,
      title: 'Baustellen in Hamburg',
      selection: reason,
      subtitle: reason,
      disclosure:
          'Nur datierte Planungshilfe, keine aktuelle Sperrmeldung. '
          'Ein leeres Ergebnis sagt nichts über die Durchfahrt aus. '
          'Freie und Hansestadt Hamburg, Behörde für Verkehr und Mobilitätswende · DL-DE BY 2.0',
      query: (_) async {
        final data = await RoadCatalog.load(drive.now, store: widget.store);
        if (data == null || data.initial) {
          return (catalog: data, matches: const <RoadworkMatch>[]);
        }
        final levels = drive.routing.crossings(path);
        return (catalog: data, matches: await _matchLocal(path, data, levels));
      },
      describe: (result, now) {
        final data = result.catalog;
        if (data == null || data.initial) {
          return const Text('Keine datierten Baustellen gespeichert.');
        }
        final notices = roadworkNotices(
          path,
          result.matches,
          now: now,
          along: 0,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(data.label(data.stamps['baustelle']!, now)),
            const Text(
              'Abfahrt jetzt ohne Pausen · Ortszeit Hamburg · Durchfahrt ±2 Minuten. '
              'Änderungen und weitere Arbeiten möglich. Hinweise vor Ort beachten.',
            ),
            if (path.seconds == null)
              const Text('Durchfahrtszeit unbekannt.')
            else if (notices.isEmpty)
              const Text(
                'Für das Zeitfenster keine Meldung zugeordnet · Lage offen.',
              )
            else
              for (final notice in notices) _details(context, notice, null),
          ],
        );
      },
    );
  }

  static Future<List<RoadworkMatch>> _matchLocal(
    DriveRoute route,
    RoadCatalog catalog,
    List<RoadCrossing> levels,
  ) => Isolate.run(() => matchRoadworks(route, catalog.works, levels));

  Widget _details(
    BuildContext context,
    RoadworkNotice notice,
    String? provider,
  ) {
    final hit = notice.match, work = hit.work;
    final direction = switch (hit.direction) {
      WorkDirection.both => 'Beide Richtungen',
      WorkDirection.aligned => 'Fahrtrichtung passt',
      WorkDirection.unspecified => 'Richtung nicht angegeben',
      _ => 'Richtung unklar',
    };
    final flow = switch (notice.flow) {
      0 when notice.conflict =>
        'Fließender Verkehr trotz möglicher Sperrung · Angaben widersprüchlich',
      0 => 'Fließender Verkehr',
      1 => 'Zäher Verkehr',
      2 => 'Stau',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Text(work.title, style: Theme.of(context).textTheme.titleMedium),
        Text(
          [
            if (notice.historical)
              'Historisch oder ohne verlässlichen Zeitstempel',
            '${meters(notice.ahead)} ab Start · $direction',
            if (hit.distance > 8) 'Seitlicher Abstand · Zuordnung unsicher',
            'Geschätzte Durchfahrt ${_time(notice.enter)} Uhr',
            if (work.schedule.uncertain)
              'Einzelne Bauzeiten unklar'
            else if (notice.overlap < 1)
              'Durchfahrt am Rand des Zeitfensters',
            if (provider != null && flow != null) '$provider · $flow',
          ].join('\n'),
          style: TextStyle(color: context.muted),
        ),
        const SizedBox(height: 6),
        Text('${work.begin} bis ${work.end} · ${work.scope}'),
        const SizedBox(height: 4),
        Text(
          [
            if (work.organization.isNotEmpty) work.organization,
            if (work.updated case final updated?)
              'Geändert ${_time(updated)} Uhr',
          ].join(' · '),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
