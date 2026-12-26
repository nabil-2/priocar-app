part of 'sheets.dart';

class RoutingSettings extends StatelessWidget {
  const RoutingSettings(this.drive, {super.key});
  final Drive drive;
  TrafficRouting get r => drive.routing;

  Future<void> _edit(BuildContext context, {bool remove = false}) async {
    if (remove) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Routes-Schlüssel löschen?'),
          content: Text(
            r.saved
                ? 'Die automatischen Google-Anfragen enden. Der Schlüssel bleibt in Google Cloud gültig.'
                : 'Der Schlüssel für den einmaligen Fahrzeitvergleich wird vom Gerät entfernt. Er bleibt in Google Cloud gültig.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Löschen'),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
    }
    final result = await r.edit(remove: remove);
    if (!context.mounted || result == 'cancelled') return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(switch (result) {
          'saved' => 'Automatische Google-Anfragen aktiviert.',
          'deleted' => 'Schlüssel vom Gerät entfernt.',
          _ => 'Änderung fehlgeschlagen. Einstellungen prüfen.',
        }),
      ),
    );
  }

  Future<void> _changeEnergy(BuildContext context, bool rate) async {
    final unit = r.electric ? 'kWh' : 'l';
    final value = await showDialog<double>(
      context: context,
      builder: (c) {
        final form = GlobalKey<FormState>();
        var input = (rate ? r.consumption : r.price).toString().replaceAll(
          '.',
          ',',
        );
        double? parsed() => double.tryParse(input.trim().replaceAll(',', '.'));
        return AlertDialog(
          title: Text(rate ? 'Verbrauch · $unit/100 km' : 'Preis · €/$unit'),
          content: Form(
            key: form,
            child: TextFormField(
              initialValue: input,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (v) => input = v,
              validator: (_) {
                final n = parsed();
                return n != null &&
                        n.isFinite &&
                        (rate ? n > 0 && n <= 200 : n >= 0 && n <= 100)
                    ? null
                    : 'Bitte gültigen Wert eingeben';
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) Navigator.pop(c, parsed());
              },
              child: const Text('Speichern'),
            ),
          ],
        );
      },
    );
    if (value != null && context.mounted) {
      r.configure(rate: rate ? value : null, cost: rate ? null : value);
    }
  }

  Widget _choice<T>(
    String title,
    T selected,
    Map<T, String> values,
    ValueChanged<T> change,
  ) => ListTile(
    title: Text(title),
    subtitle: DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        value: selected,
        isExpanded: true,
        items: [
          for (final v in values.entries)
            DropdownMenuItem(
              value: v.key,
              child: Text(v.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (value) {
          if (value != null) change(value);
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Verkehr & Routes API')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: drive,
        builder: (context, _) {
          final unit = r.electric ? 'kWh' : 'l';
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              GroupPanel(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.traffic_outlined,
                      color: context.accent,
                    ),
                    title: Text(r.status),
                    subtitle: Text('Heute ${r.used} von ${r.limit} Einheiten'),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: LinearProgressIndicator(
                      value: (r.used / r.limit).clamp(0, 1),
                    ),
                  ),
                  ListTile(
                    title: Text(
                      r.saved ? 'Schlüssel ersetzen' : 'Routes API einrichten',
                    ),
                    subtitle: Text(
                      drive.parked
                          ? 'Verschlüsselt auf diesem Gerät'
                          : 'Bitte im Stand einrichten',
                    ),
                    leading: const Icon(Icons.key_rounded),
                    onTap: r.editing || !drive.parked
                        ? null
                        : () => _edit(context),
                  ),
                  if (r.saved || r.legacy)
                    ListTile(
                      title: const Text('Routes-Schlüssel löschen'),
                      subtitle: r.saved
                          ? null
                          : const Text('Nur für Einzelvergleiche'),
                      leading: const Icon(Icons.delete_outline),
                      onTap: r.editing
                          ? null
                          : () => _edit(context, remove: true),
                    ),
                  _choice('Tageslimit', r.limit, {
                    for (final n in TrafficRouting.limits) n: '$n Einheiten',
                  }, (v) => r.configure(daily: v)),
                ],
              ),
              const _SettingsNote(
                'Mit Schlüssel ruft PrioCar Verkehr automatisch ab, auch während der Fahrt. Route und Matrixziel zählen je einmal, auch bei Fehlern. Stauabschnitte und Maut können teurer sein. Das Limit gilt für dieses Gerät bis Mitternacht. Kosten und Projektkontingente verwaltest du bei Google.',
              ),
              TextButton(
                onPressed: () async {
                  try {
                    await launchUrl(
                      Uri.parse(
                        'https://developers.google.com/maps/documentation/routes/usage-and-billing',
                      ),
                      mode: LaunchMode.externalApplication,
                    );
                  } catch (_) {}
                },
                child: const Text('Abrechnung und Kontingente'),
              ),
              const SectionLabel('Unterwegs'),
              SwitchListTile.adaptive(
                title: const Text('Offene Verkehrsdaten'),
                subtitle: const Text(
                  'Ohne passende Google-Prognose die Verkehrslage der Stadt schätzen. Abfrage für einen Kartenausschnitt ohne Ziel. Hamburger Baustellen werden stadtweit ohne Koordinaten abgerufen, auch mit Google-Prognose.',
                ),
                value: r.municipal,
                onChanged: r.setMunicipal,
              ),
              GroupPanel(
                children: [
                  _choice(
                    'Umweg anbieten ab',
                    r.minimumSaving,
                    {
                      for (final n in [2, 3, 5, 7, 10, 15])
                        n: '$n Minuten Ersparnis',
                    },
                    (n) => r.configure(saving: n),
                  ),
                  SwitchListTile.adaptive(
                    title: const Text('Ankunft auf der Zielseite'),
                    subtitle: const Text(
                      'Google Maps bevorzugt die Straßenseite des Zielpunkts.',
                    ),
                    value: r.sideOfRoad,
                    onChanged: (v) => r.configure(side: v),
                  ),
                  SwitchListTile.adaptive(
                    title: const Text('Abholpunkt bevorzugen'),
                    subtitle: const Text(
                      'Google Maps sucht eine geeignete Haltemöglichkeit. Beschilderung vor Ort beachten.',
                    ),
                    value: r.pickup,
                    onChanged: (v) => r.configure(stop: v),
                  ),
                ],
              ),
              const _SettingsNote(
                'PrioCar führt auf der eigenen Route. Bei abweichendem Verlauf bleibt die Fahrzeit von PrioCar maßgeblich. Den Eingang kannst du auch ohne Schlüssel auf der Karte ändern.',
              ),
              const SectionLabel('Fahrkosten'),
              GroupPanel(
                children: [
                  _choice(
                    'Antrieb',
                    r.engine,
                    TrafficRouting.engines,
                    (v) => r.configure(motor: v),
                  ),
                  ListTile(
                    title: const Text('Verbrauch'),
                    subtitle: Text(
                      '${r.consumption.toStringAsFixed(1)} $unit/100 km',
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _changeEnergy(context, true),
                  ),
                  ListTile(
                    title: const Text('Energiepreis'),
                    subtitle: Text('${r.price.toStringAsFixed(2)} €/$unit'),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _changeEnergy(context, false),
                  ),
                  _choice('Mautpass bei Google Maps', r.tollPass ?? '', {
                    '': 'Kein Pass',
                    ...googleTollPasses,
                  }, r.setPass),
                ],
              ),
              const _SettingsNote(
                'Startwerte sind Beispiele. Für Strom und Hybrid gilt dein eigener Durchschnitt. Preise für Maut werden getrennt angezeigt, sofern verfügbar.',
              ),
            ],
          );
        },
      ),
    ),
  );
}
