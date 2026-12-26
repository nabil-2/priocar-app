part of 'sheets.dart';

class TrafficSettingsPage extends StatefulWidget {
  const TrafficSettingsPage(this.drive, {super.key});
  final Drive drive;
  @override
  State<TrafficSettingsPage> createState() => _TrafficSettingsState();
}

class _TrafficSettingsState extends State<TrafficSettingsPage> {
  Drive get d => widget.drive;
  final _key = TextEditingController();
  bool _edit = false, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _status();
  }

  Future<void> _status() async {
    if (!d.tomTom) return;
    final issue = await d.trafficIssue();
    if (!mounted || !d.tomTom || _busy) return;
    setState(() {
      _error = switch (issue) {
        'key' =>
          'TomTom hat den Schlüssel abgelehnt. Prüfe den Zugang zur Traffic API.',
        'quota' => 'TomTom meldet ein Anfragelimit. Prüfe dein Kontingent.',
        'offline' => 'TomTom war zuletzt nicht erreichbar.',
        _ => null,
      };
    });
  }

  @override
  void dispose() {
    if (_edit) unawaited(d.protectKey(false));
    _key.dispose();
    super.dispose();
  }

  Future<void> _editing(bool visible) async {
    await d.protectKey(visible);
    if (!mounted) {
      if (visible) await d.protectKey(false);
      return;
    }
    _key.clear();
    setState(() {
      _edit = visible;
      _error = null;
    });
  }

  Future<void> _store(bool remove) async {
    if (_busy) return;
    final value = _key.text.trim();
    if (!remove &&
        (value.startsWith('AIza') ||
            !RegExp(r'^[A-Za-z0-9_-]{16,128}$').hasMatch(value))) {
      setState(() => _error = 'Bitte einen TomTom-API-Schlüssel eingeben.');
      return;
    }
    try {
      if (remove) {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('TomTom-Schlüssel löschen?'),
            content: const Text(
              'PrioCar verwendet dann wieder die offenen Verkehrsdaten.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Abbrechen'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Löschen'),
              ),
            ],
          ),
        );
        if (confirm != true || !mounted) return;
      }
      setState(() => _busy = true);
      await d.trafficKey(remove ? 'clear' : 'save', remove ? null : value);
      if (!mounted) return;
      if (!remove) d.setTraffic(true);
      await _editing(false);
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Der Schlüssel konnte nicht geändert werden.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Verkehrsdaten')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (_, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            const SectionLabel('Auf der Hauptkarte'),
            GroupPanel(
              children: [
                SwitchListTile(
                  title: const Text('Verkehrslage'),
                  value: d.traffic,
                  subtitle: Text(d.trafficDetail),
                  onChanged: _busy ? null : d.setTraffic,
                ),
              ],
            ),
            const _SettingsNote(
              'Grün bedeutet fließend, Orange dicht, Rot zäh und Dunkelrot Stau. Bei einer farblosen Straße kann die Messung fehlen. Die offenen Dienste brauchen keinen Schlüssel.',
            ),
            const SectionLabel('PrioCar und Android Auto'),
            GroupPanel(
              children: [
                ListTile(
                  title: const Text('Offene Verkehrsdaten'),
                  subtitle: const Text(
                    'Hamburg und Umgebung, Köln, Barcelona, Bordeaux und Nantes. Je nach Straße sind Messungen verfügbar.',
                  ),
                  trailing: d.tomTom
                      ? null
                      : Icon(Icons.check_rounded, color: context.accent),
                ),
                ListTile(
                  title: const Text('TomTom Traffic'),
                  subtitle: Text(
                    d.tomTom
                        ? 'Schlüssel auf diesem Gerät gespeichert'
                        : 'Internationale Abdeckung mit eigenem Schlüssel',
                  ),
                  trailing: d.tomTom
                      ? Icon(Icons.check_rounded, color: context.accent)
                      : null,
                ),
              ],
            ),
            const _SettingsNote(
              'Unter „Verkehr & Routes API“ kannst du die Google-Prognose für eine passende geplante Strecke aktivieren. Diese Abfrage liefert keine Verkehrskarte der Umgebung.',
            ),
            const _SettingsNote(
              'Mit TomTom erhält der Anbieter Anfragen für den sichtbaren Kartenausschnitt. Je nach Tarif können Kosten entstehen. Die Farben ändern die PrioCar-Route nicht.',
            ),
            if (_edit) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _key,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: 'TomTom Traffic API-Key',
                  border: OutlineInputBorder(),
                ),
              ),
              const _SettingsNote(
                'Speichern aktiviert die Verkehrslage. Der Anbieter prüft den Schlüssel bei der ersten Kartenanfrage.',
              ),
            ],
            if (_error != null) _SettingsNote(_error!, color: context.gold),
            if (_busy) const LinearProgressIndicator(),
            if (!_edit && !d.tomTom)
              OutlinedButton(
                onPressed: _busy ? null : () => _editing(true),
                child: const Text('TomTom einrichten'),
              ),
            if (!_edit && d.tomTom)
              TextButton(
                onPressed: _busy ? null : () => _store(true),
                child: const Text('TomTom-Schlüssel löschen'),
              ),
            if (_edit) ...[
              FilledButton(
                onPressed: _busy ? null : () => _store(false),
                child: const Text('Speichern und aktivieren'),
              ),
              TextButton(
                onPressed: _busy ? null : () => _editing(false),
                child: const Text('Abbrechen'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
