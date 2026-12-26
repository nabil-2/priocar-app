import 'package:flutter/material.dart';

import 'drive.dart';
import 'journey_planner.dart';
import 'journey_tools.dart';
import 'route.dart';
import 'route_check.dart';
import 'route_reliability.dart';

Duration reliabilityExtras(JourneyDraft? draft) {
  if (draft == null) return Duration.zero;
  final e = draft.extras;
  return Duration(
    minutes:
        e.parking +
        e.walking +
        e.reserve +
        draft.visits.reversed.skip(1).fold<int>(0, (n, v) => n + v.minutes),
  );
}

class ReliabilityPreview extends StatefulWidget {
  const ReliabilityPreview(
    this.drive,
    this.routes,
    this.selected,
    this.draft,
    this.onSelected, {
    super.key,
  });
  final Drive drive;
  final List<DriveRoute> routes;
  final int selected;
  final JourneyDraft? draft;
  final ValueChanged<int>? onSelected;
  @override
  State<ReliabilityPreview> createState() => _ReliabilityState();
}

class _ReliabilityState extends State<ReliabilityPreview> {
  DateTime? choice;
  int walking = 0;
  DateTime? get deadline => choice ?? widget.draft?.deadline;
  Duration get extra =>
      reliabilityExtras(widget.draft) + Duration(minutes: walking);

  Future<void> pick() async {
    final now = widget.drive.now.toLocal();
    final initial = deadline ?? now.add(const Duration(hours: 1));
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: 'Heute oder morgen ankommen',
      cancelText: 'Abbrechen',
      confirmText: 'Übernehmen',
    );
    if (!mounted || time == null || !widget.drive.parked) return;
    final day = widget.drive.now.toLocal();
    DateTime target(int offset) =>
        DateTime(day.year, day.month, day.day + offset, time.hour, time.minute);
    final at = target(0).isAfter(day) ? target(0) : target(1);
    if (at.hour != time.hour || at.minute != time.minute) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Diese Ortszeit entfällt bei der Zeitumstellung.'),
        ),
      );
      return;
    }
    setState(() => choice = at);
  }

  ReliabilityPlan? plan(DriveRoute route, DateTime now) {
    final drive = widget.drive, traffic = drive.routing.info(route);
    final fresh =
        traffic != null &&
        identical(route, traffic.route) &&
        traffic.start == 0 &&
        !traffic.at.isAfter(now) &&
        now.difference(traffic.at) <= const Duration(minutes: 2) &&
        (traffic.expires == null || traffic.expires!.isAfter(now));
    return drive.reports
        .reliability(route, now)
        .plan(
          baseline: route.seconds,
          now: now,
          traffic: fresh ? traffic.seconds : null,
          deadline: deadline,
          extra: extra,
        );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.drive;
    if (d.demo) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: d.reports,
      builder: (context, _) {
        final now = d.now.toLocal();
        return RouteCheck<List<ReliabilityPlan?>>(
          drive: d,
          route: widget.routes[widget.selected],
          localOnly: true,
          maxAge: const Duration(minutes: 1),
          title: 'Zuverlässig zum Termin',
          icon: Icons.access_time,
          disclosure:
              'Lokal für dieselbe Strecke und ähnliche Abfahrten in den letzten 180 Tagen. Pro Tag zählt eine Fahrt. Für spätere Zeiten fehlen aktuelle Stau-, Brücken- und Schrankenprognosen.',
          selection: (
            deadline,
            extra,
            d.reports.revision,
            d.reports.comparisons,
            Object.hashAll(widget.routes),
          ),
          controls: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton(
                onPressed: pick,
                child: Text(
                  deadline == null
                      ? 'Ankunft wählen'
                      : 'Ankunft bis ${journeyClock(deadline!.toLocal(), now)} Uhr',
                ),
              ),
              if (widget.draft == null)
                MinuteChoice(
                  'Fußweg',
                  walking,
                  (n) => setState(() => walking = n),
                ),
              if (widget.draft != null)
                Text(
                  'Aus der Planung · ${extra.inMinutes} Min. für Stopps, Parken, Fußweg und Puffer',
                ),
              if (!d.reports.comparisons)
                const Text('Lokale Fahrzeiten sind deaktiviert.'),
            ],
          ),
          query: (_) async {
            final at = d.now.toLocal();
            return [for (final r in widget.routes) plan(r, at)];
          },
          describe: (plans, at) {
            final best = reliableAlternative(plans);
            String minutes(double n) => '${(n / 60).ceil()} Min.';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Abfahrt jetzt · ${journeyClock(at.toLocal(), at.toLocal())} Uhr',
                ),
                for (final (i, row) in plans.indexed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Route ${i + 1}'),
                    subtitle: Text(
                      row == null
                          ? 'Keine Fahrzeit verfügbar.'
                          : [
                              '${row.current.count == 0 ? "Plan" : "Im Mittel"} ${minutes(row.current.mean)} Fahrt${row.current.traffic ? " · mit aktueller Verkehrslage" : ""}',
                              if (row.current.upper case final limit?) ...[
                                'Obere Schätzung ${minutes(limit)} · ${row.current.count} Vergleichstage',
                                if (row.current.hits case final hits?)
                                  'Bei Abfahrt jetzt hätten $hits von ${row.current.count} Verläufen gereicht.',
                              ] else
                                'Vergleichstage · ${row.current.count}. Keine verlässliche Obergrenze.',
                              if (deadline != null)
                                if (row.latest case final t?)
                                  'Spätester passender Start im Vergleich um ${journeyClock(t, at.toLocal())} Uhr · ${row.later!.count} Vergleichstage'
                                else
                                  'Kein Start mit passender Obergrenze gefunden.',
                              if (row.validation.total > 0)
                                'Rückprüfung · ${row.validation.hits} von ${row.validation.total} späteren Fahrten innerhalb der Obergrenze. Mittlere Spanne ${row.validation.width.round()} s.',
                            ].join('\n'),
                    ),
                  ),
                if (best != null) ...[
                  Text(
                    'Niedrigste Obergrenze bei Abfahrt jetzt · Route ${best.index + 1}. Im Mittel ${best.cost.ceil()} s mehr als die schnellste Route.',
                  ),
                  if (widget.onSelected != null &&
                      best.index != widget.selected)
                    TextButton(
                      onPressed: () => widget.onSelected!(best.index),
                      child: const Text('Zuverlässige Route auswählen'),
                    ),
                ],
                if (plans.any(
                  (plan) => plan?.current.upper != null || plan?.latest != null,
                ))
                  const Text(
                    'Zielwert 9 von 10 bei vergleichbaren Bedingungen. Spätere Starts im 5-Minuten-Raster. Geänderte Verkehrsmuster können die Schätzung verschieben. Keine Zusage.',
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
