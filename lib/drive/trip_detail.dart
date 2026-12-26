part of 'reports_page.dart';

class TripDetails extends StatelessWidget {
  const TripDetails(this.reports, this.trip, {super.key});
  final TripReports reports;
  final TripReport trip;

  Future<void> _rename(BuildContext context) async {
    String name = trip.title ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Fahrt benennen'),
        scrollable: true,
        content: TextFormField(
          initialValue: name,
          maxLength: 60,
          autofocus: true,
          onChanged: (value) => name = value,
          decoration: const InputDecoration(
            labelText: 'Name auf diesem Gerät',
            hintText: 'Zum Beispiel Heimweg',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Abbrechen'),
          ),
          if (trip.title != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Text('Entfernen'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, name),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    if (context.mounted && result != null) reports.rename(trip, result);
  }

  Future<void> _remove(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Diese Fahrt löschen?'),
        content: Text(
          '${_date(trip)}\n${_route(trip)} · ${_duration(trip.elapsed)}',
        ),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (!context.mounted || confirmed != true) return;
    reports.remove(trip);
    await reports.settled;
    if (context.mounted) Navigator.maybePop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = trip;
    final motion = t.motion;
    final stats = t.stats;
    final earlier = reports.compareWithPast(t);
    final covered = motion.observedMs,
        all = t.ended!.difference(t.departure!).inMilliseconds;
    final gap = (all - covered).clamp(0, all > 0 ? all : 0);
    final description = switch (t.trafficSource) {
      TrafficSource.manual => 'Deine Angabe bei Abfahrt',
      TrafficSource.routes => 'Verkehrsdaten der Route bei Abfahrt',
      TrafficSource.city => 'Öffentliche Verkehrsdaten bei Abfahrt',
      TrafficSource.pace =>
        'Grobe Schätzung aus Fahrzeit und Streckenplanung. Auch Ampeln und Halte können den Unterschied erklären.',
      TrafficSource.legacy => 'Übernommene Angabe',
      null => 'Für diese Fahrt lagen zu wenige Verkehrsdaten vor.',
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fahrtdetails'),
        actions: [
          if (trip.id != null)
            IconButton(
              onPressed: () => _rename(context),
              tooltip: 'Fahrt benennen',
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            ListenableBuilder(
              listenable: reports,
              builder: (context, _) => Text(
                _route(t),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 4),
            Text([_date(t), if (!t.legacy) _time(t.ended!)].join(' – ')),
            const SizedBox(height: 14),
            GroupPanel(
              children: [
                _Block([
                  Wrap(
                    spacing: 26,
                    runSpacing: 12,
                    children: [
                      _Metric('Fahrzeit', _duration(t.elapsed)),
                      if (covered > 0)
                        _Metric('Gemessen', _distance(motion.meters)),
                      if (motion.meanKmh case final speed?)
                        _Metric('Durchschnitt', '${_decimal(speed)} km/h'),
                    ],
                  ),
                  if (t.legacy)
                    const _Note(
                      'Aus der früheren Vergleichsliste übernommen. Nur das Zeitfenster und die damaligen Messwerte sind bekannt.',
                    )
                  else if (t.recovered)
                    const _Note(
                      'Nach Unterbrechung wiederhergestellt. Die Messung endet beim letzten gespeicherten Zwischenstand.',
                    )
                  else
                    Text(
                      [
                        if (t.arrived)
                          'Ankunft bestätigt'
                        else if (t.routeKey != null)
                          'Ankunft nicht bestätigt'
                        else
                          'Messung beendet',
                        if (t.detour) 'Route geändert',
                        if (t.extraStop) 'Längerer Halt',
                        if (t.interrupted) 'Messung unterbrochen',
                      ].join(' · '),
                    ),
                  if (t.plannedMeters case final distance?)
                    _Note('Geplante Strecke · ${_distance(distance)}'),
                  if (t.id == null && !t.compare)
                    const _Note(
                      'Nur im Arbeitsspeicher. Diese Fahrt wird nicht dauerhaft gespeichert.',
                    ),
                ]),
              ],
            ),
            if (covered > 0) ...[
              const SectionLabel('Fahren & Halten'),
              GroupPanel(
                children: [
                  _Block([
                    _Segments([
                      (motion.movingMs, context.accent),
                      (motion.stoppedMs, context.gold),
                      (gap, context.muted.withValues(alpha: .35)),
                    ]),
                    _Line(
                      'In Bewegung',
                      _duration(motion.movingMs / 1000),
                      color: context.accent,
                    ),
                    _Line(
                      'Im Stand',
                      _duration(motion.stoppedMs / 1000),
                      color: context.gold,
                    ),
                    if (motion.causes.total > 0) ...[
                      const Divider(),
                      const Text('Davon geschätzt · gerundet'),
                      for (final (cause, label) in const [
                        (StopCause.red, 'Rotlicht'),
                        (StopCause.queue, 'Rückstau'),
                        (StopCause.blocked, 'Ausfahrt blockiert'),
                        (StopCause.other, 'Sonstiges oder unklar'),
                      ])
                        _Line(label, _duration(motion.causes[cause] / 1000)),
                    ],
                    if (motion.causes.rollingMs >= 1000)
                      _Line(
                        'Zeitverlust beim Rollen · geschätzt',
                        _duration(motion.causes.rollingMs / 1000),
                      ),
                    if (gap > 0)
                      _Line(
                        'Ohne Messung',
                        _duration(gap / 1000),
                        color: context.muted,
                      ),
                    _Line('Halte ab 3 Sekunden', '${motion.stops}'),
                    if (motion.stops > 0)
                      _Line(
                        'Längster Halt',
                        _duration(motion.longestStopMs / 1000),
                      ),
                  ]),
                ],
              ),
              if (motion.comfort.attempted) ...[
                const SectionLabel('Fahrkomfort'),
                GroupPanel(
                  children: [
                    _Block([
                      _Line(
                        'Erfasst',
                        '${(100 * motion.comfort.coverage(all)).floor()} % der Fahrzeit',
                      ),
                      if (motion.comfort.rms(all) case final rms?) ...[
                        _Line('Ruck · Effektivwert', '${_decimal(rms)} m/s³'),
                        _Line('Bremsphasen', '${motion.comfort.brakes}'),
                        _Line(
                          'Stärkere Verzögerung',
                          _duration(motion.comfort.braking),
                        ),
                        _Line(
                          'Verzögerung maximal',
                          '${_decimal(motion.comfort.peakBrake)} m/s²',
                        ),
                        _Line(
                          'Querbeschleunigung maximal',
                          '${_decimal(motion.comfort.peakLateral)} m/s²',
                        ),
                        _Line('Vertikale Stöße', '${motion.comfort.bumps}'),
                        _Line(
                          'Vertikale Spitze',
                          '${_decimal(motion.comfort.peakVertical)} m/s²',
                        ),
                        if (motion.comfort.peakAt > 0 &&
                            motion.comfort.brakes > 0)
                          _Line(
                            'Stärkste Verzögerung nach',
                            _duration(motion.comfort.peakAt),
                          ),
                        const Text(
                          'Bremsungen können notwendig sein. Keine Bewertung des Fahrstils.',
                        ),
                      ] else
                        Text(
                          motion.comfort.loose
                              ? 'Halterung oder Ausrichtung unsicher. Keine Auswertung.'
                              : 'Zu wenig verlässlich erfasste Messzeit.',
                        ),
                    ]),
                  ],
                ),
              ],
              const SectionLabel('Geschwindigkeit'),
              GroupPanel(
                children: [
                  _Block([
                    if (motion.movingKmh case final moving?)
                      _Line('In Bewegung', '${_decimal(moving)} km/h'),
                    _Line('Höchstwert', '${_decimal(motion.peak)} km/h'),
                    const Divider(),
                    for (final (i, label) in const [
                      'Unter 2',
                      '2 bis < 15',
                      '15 bis < 30',
                      '30 bis < 50',
                      'Ab 50',
                    ].indexed) ...[
                      _Line(
                        '$label km/h',
                        _duration(motion.milliseconds[i] / 1000),
                      ),
                      LinearProgressIndicator(
                        value: motion.milliseconds[i] / covered,
                        backgroundColor: context.accent.withValues(alpha: .10),
                        borderRadius: BorderRadius.circular(4),
                        minHeight: 6,
                      ),
                    ],
                  ]),
                ],
              ),
            ],
            const SectionLabel('Verkehr & Hinweise'),
            GroupPanel(
              children: [
                _Block([
                  _Line('Verkehr', t.traffic?.label ?? 'Unbekannt'),
                  _Note(description),
                  const Divider(),
                  _Line(
                    'Ampelhinweise',
                    t.changedMode
                        ? 'Gewechselt'
                        : t.live
                        ? 'Ein'
                        : 'Aus',
                  ),
                ]),
                if (stats.available) ..._results(context, stats),
              ],
            ),
            if (t.routeKey != null || t.google != null) ...[
              const SectionLabel('Zeitvergleich'),
              GroupPanel(
                children: [
                  _Block([
                    if (t.comparable) ...[
                      if (t.baseline case final reference?)
                        _Comparison(
                          'Schätzung bei Abfahrt',
                          reference,
                          t.elapsed,
                        ),
                      if (t.google case final google?)
                        _Comparison(
                          'Google Maps',
                          google,
                          t.elapsed,
                          manual: t.manual,
                        ),
                      if (earlier != null) ...[
                        _Comparison(
                          '${earlier.withoutHints ? "Ohne Hinweise" : "Mit Hinweisen"} · ${earlier.count == 1 ? 'eine frühere Fahrt' : 'Median aus ${earlier.count} Fahrten'}',
                          earlier.median,
                          t.elapsed,
                        ),
                        if (earlier.count >= 3)
                          _Note(
                            'Die mittlere Hälfte lag zwischen ${_duration(earlier.low)} und ${_duration(earlier.high)}.',
                          ),
                        if (earlier.count < 3)
                          const _Note(
                            'Erste Orientierung · noch sehr unsicher bei so wenigen Fahrten.',
                          ),
                        if (!earlier.matchedTime)
                          const _Note(
                            'Anderes Zeitfenster oder anderer Wochentagstyp.',
                          ),
                        if (!earlier.matchedTraffic)
                          const _Note(
                            'Die Verkehrslage war unterschiedlich oder unbekannt.',
                          ),
                      ] else if (t.sample && reports.comparisons && t.compare)
                        const _Note(
                          'Für diese Strecke ist noch keine frühere Vergleichsfahrt vorhanden.',
                        )
                      else if (t.changedMode)
                        const _Note(
                          'Die Ampelhinweise wurden unterwegs umgeschaltet.',
                        ),
                      if (earlier != null ||
                          t.google != null ||
                          t.baseline != null)
                        const _Note(
                          'Zeitunterschiede belegen keine Ersparnis durch PrioCar.',
                        ),
                    ] else ...[
                      if (t.baseline case final seconds?)
                        _Line('Plan bei Abfahrt', _duration(seconds)),
                      if (t.google case final seconds?)
                        _Line('Google Maps bei Abfahrt', _duration(seconds)),
                      const _Note(
                        'Kein direkter Zeitvergleich. Die Fahrt wurde nicht durchgehend auf der geplanten Strecke bis zum Ziel gemessen.',
                      ),
                    ],
                  ]),
                ],
              ),
            ],
            if (motion.fixes > 0) ...[
              const SectionLabel('Messqualität'),
              GroupPanel(
                children: [
                  _Block([
                    if (all > 0)
                      _Line(
                        'Erfasste Fahrzeit',
                        covered >= all
                            ? '100 %'
                            : covered * 1000 >= all * 999
                            ? '> 99,9 %'
                            : '${_decimal(covered / all * 100)} %',
                      ),
                    _Line('Messpunkte', '${motion.fixes}'),
                    if (motion.meanAccuracy case final accuracy?)
                      _Line(
                        'Mittlere GPS-Ungenauigkeit',
                        '${_decimal(accuracy)} m',
                      ),
                    _Line('Lücken über 10 Sekunden', '${motion.gaps}'),
                    const _Note(
                      'Entfernung und Tempo sind aus den gemessenen Geschwindigkeiten geschätzt. Lücken zählen zur Fahrzeit, aber nicht als Stillstand oder für den Durchschnitt.',
                    ),
                  ]),
                ],
              ),
            ],
            const SizedBox(height: 16),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: context.signalRed),
              onPressed: () => _remove(context),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Diese Fahrt löschen'),
            ),
          ],
        ),
      ),
    );
  }

  Iterable<Widget> _results(BuildContext context, ForecastStats stats) sync* {
    final paired = stats.paired;
    final known = stats.green + stats.outside;
    yield const Divider();
    yield _Block([
      const Text('Ampelprognosen', style: _heading),
      if (paired > 0) ...[
        Wrap(
          spacing: 24,
          runSpacing: 12,
          children: [
            _Metric('auf 4 s genau', '${stats.correct} von $paired'),
            _Metric('Mittlere Abweichung', _seconds(stats.totalError / paired)),
          ],
        ),
        LinearProgressIndicator(
          value: stats.correct / paired,
          borderRadius: BorderRadius.circular(4),
        ),
      ] else
        const _Note('Keine bestätigten Prognosen.'),
    ]);
    final worst = trip.checks.where((c) => c.error != null).toList()
      ..sort((a, b) => b.error!.abs().compareTo(a.error!.abs()));
    yield _Details('Prognosen im Detail', [
      for (final p in [Phase.green, Phase.amber, Phase.red])
        if (stats.counts[p] case final count?)
          Text('${_label(p)} · ${stats.hits[p] ?? 0} von $count auf 4 s genau'),
      if (stats.worstError.abs() > 4)
        Text(
          'Größte Abweichung${worst.isEmpty ? '' : ' bei ${worst.first.name}'}\n${worst.isEmpty ? 'Der Wechsel' : worst.first.target.de} kam ${stats.worstError.abs().round()} s ${stats.worstError > 0 ? "später" : "früher"}.',
        ),
      const _Note(
        'Pro Wechsel zählt höchstens eine Schätzung je Vorlauf bis 10 s, über 10 bis 30 s und über 30 s.',
      ),
      _Note(
        '${stats.noForecast} ohne Prognose · ${stats.missing} ohne spätere Bestätigung',
      ),
      if (known + stats.unknown > 0)
        Text(
          'Berechnete Ankunft bei gleichem Tempo\n${stats.green} von $known im gemeldeten Grün · ${stats.unknown} offen. Die tatsächliche Überfahrt wird hier nicht bewertet.',
        ),
    ]);
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.color});
  final String label, value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    spacing: 12,
    runSpacing: 4,
    children: [
      if (color == null)
        Text(label)
      else
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 10, color: color),
            const SizedBox(width: 8),
            Flexible(child: Text(label)),
          ],
        ),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
    ],
  );
}

class _Segments extends StatelessWidget {
  const _Segments(this.pieces);
  final List<(int, Color)> pieces;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: Row(
      children: [
        for (final (amount, color) in pieces)
          if (amount > 0)
            Expanded(
              flex: amount,
              child: ColoredBox(
                color: color,
                child: const SizedBox(height: 12),
              ),
            ),
      ],
    ),
  );
}
