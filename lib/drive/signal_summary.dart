part of 'maneuver.dart';

/// The lamp always represents the latest report. The timer refers to a
/// forecast window, never to the car's travel time to the stop line.
class SignalSummary extends StatefulWidget {
  const SignalSummary(this.drive, {super.key});
  final Drive drive;

  @override
  State<SignalSummary> createState() => _SignalSummaryState();
}

class _SignalSummaryState extends State<SignalSummary> {
  int? _expandedStream;

  @override
  Widget build(BuildContext context) {
    final d = widget.drive;
    final a = d.approach!;
    final history = d.current;
    final phase = history?.last.phase;
    final status =
        phase?.de ??
        (d.signalError
            ? 'Keine Live-Daten'
            : d.history == null
            ? 'Abruf läuft'
            : 'Daten zu alt');
    final estimate = d.phoneEstimate;
    final arrival = estimate.arrival;
    final seconds = estimate.countdownSeconds;
    final expanded = _expandedStream == a.lane.stream;
    final distance = meters(a.meters);
    final timerLabel = estimate.nextCycle
        ? 'Bis zum nächsten Grünfenster'
        : phase == Phase.green
        ? 'Verbleibendes Grünfenster'
        : 'Bis zum Grünfenster';
    final arrivalText = arrival == null
        ? null
        : 'Zur Linie ≈ ${arrival.seconds.round()} s · ${arrival.label}';
    final description = [
      'Ampel $distance',
      status,
      a.lane.name,
      if (seconds != null) '$timerLabel etwa $seconds Sekunden',
      if (estimate.uncertain) 'Unsicher',
      ?estimate.speedText,
      if (estimate.referenceText case final reference?)
        '${estimate.referenceLabel} $reference',
      if (estimate.lightCount > 1) 'Grüne Welle, ${estimate.lightCount} Ampeln',
      if (estimate.average) 'Durchschnitt einschließlich Halt',
      ?arrivalText,
    ].join(', ');
    return Material(
      color: Colors.transparent,
      child: Semantics(
        button: true,
        expanded: expanded,
        hint: expanded ? 'Ampeldetails ausblenden' : 'Ampeldetails einblenden',
        child: InkWell(
          onTap: () => setState(() {
            _expandedStream = expanded ? null : a.lane.stream;
          }),
          borderRadius: BorderRadius.circular(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                excludeSemantics: true,
                label: description,
                child: _SignalRow(
                  distance: distance,
                  phase: phase,
                  estimate: estimate,
                  expanded: expanded,
                ),
              ),
              if (expanded) ...[
                const SizedBox(height: 4),
                Text(
                  '$status · ${a.lane.name}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  estimate.uncertain
                      ? 'Unsicher · ${estimate.detail}'
                      : estimate.detail,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: estimate.uncertain
                        ? context.gold
                        : context.primaryText,
                  ),
                ),
                if (arrivalText != null) Text(arrivalText),
                if (history != null)
                  Text(
                    'Letzte Meldung vor ${d.now.difference(history.last.when).inSeconds} s · Obergrenze ${d.cap} km/h',
                    style: TextStyle(color: context.muted, fontSize: 13),
                  ),
                Text(
                  'Ampel beachten. Nie für Grün beschleunigen.',
                  style: TextStyle(color: context.muted, fontSize: 13),
                ),
                const SizedBox(height: 6),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

extension on PhoneEstimate {
  String get referenceLabel => switch (referenceReason) {
    ReferenceReason.comparison => 'Vergleich',
    ReferenceReason.queue => 'Stockender Verkehr',
    ReferenceReason.staleFix => 'Letztes Tempo',
  };
}

/// Lit positions make the phase distinguishable without relying on colour.
class _SignalLamp extends StatelessWidget {
  const _SignalLamp(this.phase);
  final Phase? phase;

  @override
  Widget build(BuildContext context) {
    final lights = [
      (phase == Phase.red || phase == Phase.prepare, const Color(0xffff5b60)),
      (
        phase == Phase.amber ||
            phase == Phase.prepare ||
            phase == Phase.flashing,
        const Color(0xffffca42),
      ),
      (phase == Phase.green, const Color(0xff52e8a7)),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xff142237),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: context.night
              ? const Color(0xff58667a)
              : const Color(0xff142237),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (on, color) in lights)
              Container(
                height: 10,
                width: 10,
                margin: const EdgeInsets.symmetric(vertical: 1),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? color : const Color(0xff435269),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SignalRow extends StatelessWidget {
  const _SignalRow({
    required this.distance,
    required this.phase,
    required this.estimate,
    required this.expanded,
  });

  final String distance;
  final Phase? phase;
  final PhoneEstimate estimate;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final seconds = estimate.countdownSeconds;
    final reference = estimate.referenceKmh;
    final speed = estimate.kmh?.label ?? reference?.toString();
    final tone = reference != null
        ? context.muted
        : estimate.uncertain
        ? context.gold
        : context.primaryText;
    final tint = phaseColor(context, phase);
    final (indicator, color) = switch (estimate.arrival?.status) {
      ArrivalStatus.fits => (
        Icons.check_circle_outline_rounded,
        context.signalGreen,
      ),
      ArrivalStatus.borderline => (Icons.sync_alt_rounded, context.gold),
      ArrivalStatus.stop => (Icons.pause_circle_outline_rounded, context.gold),
      null => (null, context.muted),
    };
    final digits = TextStyle(
      height: 1.12,
      fontSize: 23,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
      letterSpacing: -.45,
      color: context.primaryText,
    );
    final timer = seconds == null
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                estimate.nextCycle
                    ? Icons.repeat_rounded
                    : Icons.timer_outlined,
                size: 21,
                color: estimate.nextCycle ? context.gold : tint,
              ),
              const SizedBox(width: 4),
              Text(
                '≈ $seconds s',
                style: digits.copyWith(
                  color: estimate.nextCycle ? context.gold : tint,
                ),
              ),
            ],
          );
    final caption = switch (estimate) {
      PhoneEstimate(referenceKmh: != null) => estimate.referenceLabel,
      PhoneEstimate(average: true) => 'inkl. Halt',
      PhoneEstimate(uncertain: true) => 'Unsicher',
      PhoneEstimate(lightCount: > 1) => '${estimate.lightCount} Ampeln',
      _ => null,
    };
    final prefix = reference != null
        ? ''
        : estimate.average
        ? 'Ø '
        : '≈ ';
    final speedField = speed == null
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (estimate.uncertain) ...[
                    Icon(
                      Icons.warning_amber_rounded,
                      color: context.gold,
                      size: 20,
                    ),
                    const SizedBox(width: 4),
                  ] else if (indicator != null && reference == null) ...[
                    Icon(indicator, color: color, size: 20),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    '$prefix$speed',
                    style: digits.copyWith(
                      color: tone,
                      fontSize: reference == null ? 25 : 21,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'km/h',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: tone,
                    ),
                  ),
                ],
              ),
              if (caption != null)
                Text(
                  caption,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tone,
                  ),
                ),
            ],
          );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 54),
      child: LayoutBuilder(
        builder: (context, box) {
          final compact =
              box.maxWidth < MediaQuery.textScalerOf(context).scale(350);
          final next = Text(
            distance,
            style: digits.copyWith(fontSize: compact ? 19 : 21),
          );
          return Row(
            children: [
              if (phase == null)
                Icon(Icons.cloud_off_outlined, color: context.muted, size: 23)
              else
                _SignalLamp(phase),
              const SizedBox(width: 8),
              Expanded(
                flex: compact ? 4 : 6,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: compact
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [next, ?timer],
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            next,
                            if (timer != null) ...[
                              const SizedBox(width: 16),
                              timer,
                            ],
                          ],
                        ),
                ),
              ),
              if (speedField != null) ...[
                SizedBox(
                  height: 30,
                  child: VerticalDivider(width: 18, color: context.hairline),
                ),
                Expanded(
                  flex: 5,
                  child: FittedBox(
                    alignment: Alignment.centerRight,
                    fit: BoxFit.scaleDown,
                    child: speedField,
                  ),
                ),
              ],
              const SizedBox(width: 3),
              Icon(
                expanded
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 20,
                color: context.muted,
              ),
            ],
          );
        },
      ),
    );
  }
}
