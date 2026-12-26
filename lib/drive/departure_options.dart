part of 'reports_page.dart';

/// Open only from a route that has successfully started. A late dialog
/// result can never be applied to a different route, including a reroute.
class DepartureOptions extends StatelessWidget {
  DepartureOptions(this.drive, {super.key}) : trip = drive.reports.current;
  final Drive drive;
  final TripReport? trip;

  static bool available(Drive d) {
    final active = d.reports.current;
    return active != null &&
        !d.demo &&
        d.parked &&
        d.canCompare &&
        d.destination != null &&
        active.departure == null &&
        !active.detour &&
        active.route != null &&
        identical(active.route, d.route);
  }

  static Future<void> open(BuildContext context, Drive drive) async {
    if (!available(drive)) return;
    final options = DepartureOptions(drive);
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => options));
  }

  bool get _valid => identical(trip, drive.reports.current) && available(drive);

  Future<void> _manual(BuildContext context) async {
    if (!_valid) return;
    final minutes = await showDialog<int>(
      context: context,
      builder: (_) => _Minutes(drive.reports.manualSeconds),
    );
    if (!context.mounted || minutes == null || !_valid) return;
    drive.reports.setManual(minutes == 0 ? null : minutes * 60.0);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bei Abfahrt')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([drive, drive.reports]),
        builder: (context, _) {
          if (!_valid) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Angaben sind nur vor der Abfahrt für die gewählte Route möglich. Der Rückblick funktioniert auch ohne Eingabe.',
                ),
              ),
            );
          }
          final t = trip!;
          final manual = drive.reports.manualSeconds;
          final forecast = t.automaticTraffic?.label;
          final goal = drive.places.displayName(drive.destination!);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Text(
                'Zum Ziel $goal',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                [
                  'Ab aktuellem Standort',
                  if (drive.viaPoints.isNotEmpty)
                    'über ${drive.viaPoints.map(drive.places.displayName).join(' → ')}',
                  _distance(t.plannedMeters!),
                  if (t.baseline case final seconds?) _duration(seconds),
                ].join(' · '),
              ),
              const SizedBox(height: 12),
              const _Note(
                'Alle Angaben sind freiwillig und gelten nur für diese Fahrt. Die Zeitmessung beginnt automatisch beim Losfahren.',
              ),
              const SectionLabel('Verkehr bei Abfahrt'),
              GroupPanel(
                children: [
                  _Block([
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final value in <TrafficLoad?>[
                          null,
                          ...TrafficLoad.values,
                        ])
                          ChoiceChip(
                            label: Text(value?.label ?? 'Automatisch'),
                            selected: t.overrideTraffic == value,
                            onSelected: (on) {
                              if (_valid) {
                                drive.reports.setTraffic(on ? value : null);
                              }
                            },
                          ),
                      ],
                    ),
                    _Note(
                      forecast == null
                          ? 'Noch keine Verkehrsdaten für diese Route. Wenn möglich folgt eine grobe Einschätzung aus dem Fahrtverlauf.'
                          : 'Automatisch erkannt · $forecast',
                    ),
                  ]),
                ],
              ),
              const SectionLabel('Zusätzlicher Zeitvergleich'),
              GroupPanel(
                children: [
                  if (t.google == null || t.manual)
                    ListTile(
                      leading: const Icon(Icons.edit_outlined),
                      title: Text(
                        manual == null
                            ? 'Google-Fahrzeit eintragen'
                            : 'Google · ${_duration(manual)} ändern',
                      ),
                      subtitle: const Text('Nur bis zum App-Ende'),
                      onTap: () => _manual(context),
                    )
                  else
                    const ListTile(
                      title: Text('Google-Schätzung übernommen'),
                      leading: Icon(Icons.check_rounded),
                      subtitle: Text(
                        'Die Schätzung bleibt nur im Arbeitsspeicher.',
                      ),
                    ),
                  RoutesComparison(drive),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.maybePop(context),
                child: const Text('Zurück zur Route'),
              ),
            ],
          );
        },
      ),
    ),
  );
}
