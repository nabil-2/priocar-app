part of 'sheets.dart';

const _commuteChannel = MethodChannel('priocar/commute');
String _shortcutTitle(PlaceTag tag) =>
    tag == PlaceTag.home ? 'Nach Hause' : 'Zur Arbeit';
String _modeTitle(CommuteMode mode) => switch (mode) {
  CommuteMode.standard => 'Standardroute',
  CommuteMode.google => 'Google-Navigation in PrioCar',
  CommuteMode.maps => 'Externe Google-Maps-App',
  CommuteMode.mapsWithTrip => 'Google Maps mit Fahrtanzeige',
};

/// Android supplies only a tag. Both address and provider come from the
/// current local library. A new assignment has no approved provider.
class CommuteLauncher {
  static const passiveSetup = RouteSettings(name: '/commute-setup');

  CommuteLauncher(this.launch) {
    _commuteChannel.setMethodCallHandler((call) async {
      if (call.method != 'launch') return;
      final tag = switch (call.arguments) {
        'home' => PlaceTag.home,
        'work' => PlaceTag.work,
        _ => null,
      };
      if (tag != null) await launch(tag);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!_active) return;
      try {
        await _commuteChannel.invokeMethod<void>('ready');
      } on Exception {
        // Only the Android phone activity owns launcher shortcuts.
      }
    });
  }

  final Future<void> Function(PlaceTag tag) launch;
  bool _active = true;
  void dispose() {
    _active = false;
    _commuteChannel.setMethodCallHandler(null);
  }
}

Future<PlaceEntry?> resolveCommute(
  BuildContext context,
  Drive d,
  PlaceTag tag, {
  bool configure = false,
  required bool Function() current,
}) async {
  final library = d.places;
  if (!library.loaded) await library.ready;
  if (!context.mounted || !current() || tag == PlaceTag.normal) return null;
  void notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  if (!library.loaded) {
    notice(_readError);
    return null;
  }
  var entry = library.tagged(tag);
  if (!configure && entry?.commute != null) return entry;
  if (!d.parked) {
    notice('Bitte den Kurzbefehl im Stand einrichten.');
    return null;
  }
  if (entry == null) {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => SearchPage._assign(d, tag)),
    );
    if (!context.mounted || !current()) return null;
    entry = library.tagged(tag);
    if (entry == null) return null;
  }
  final target = entry;
  final mode = await showModalBottomSheet<CommuteMode>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CommuteEditor(d, target, configure),
  );
  if (mode == null || !context.mounted || !current() || !d.parked) return null;
  final ok = await library.configureCommute(target, mode);
  if (!context.mounted || !current()) return null;
  final confirmed = library.tagged(tag);
  if (!ok ||
      confirmed?.original.point != target.original.point ||
      confirmed?.commute != mode) {
    notice(_writeError);
    return null;
  }
  return confirmed;
}

class _CommuteEditor extends StatefulWidget {
  const _CommuteEditor(this.drive, this.entry, this.configure);
  final Drive drive;
  final PlaceEntry entry;
  final bool configure;
  @override
  State<_CommuteEditor> createState() => _CommuteEditorState();
}

class _CommuteEditorState extends State<_CommuteEditor> {
  late CommuteMode mode = widget.entry.commute ?? CommuteMode.standard;
  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final external =
        mode == CommuteMode.maps || mode == CommuteMode.mapsWithTrip;
    final google = widget.drive.googleMap && !widget.drive.googleBusy;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _shortcutTitle(entry.tag),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(entry.original.name),
            Text(
              [
                if (entry.defaultTarget.addressPoint != null) 'Einfahrt',
                _coordinates(entry.defaultTarget.point),
              ].join(' · '),
              style: TextStyle(color: context.muted),
            ),
            const SizedBox(height: 12),
            RadioGroup<CommuteMode>(
              groupValue: external ? CommuteMode.maps : mode,
              onChanged: (next) {
                if (next != null) setState(() => mode = next);
              },
              child: Column(
                children: [
                  for (final option in [
                    CommuteMode.standard,
                    CommuteMode.google,
                    CommuteMode.maps,
                  ])
                    RadioListTile<CommuteMode>(
                      value: option,
                      contentPadding: EdgeInsets.zero,
                      enabled: option != CommuteMode.google || google,
                      title: Text(_modeTitle(option)),
                      subtitle: Text(switch (option) {
                        CommuteMode.standard =>
                          'Online erhält je nach Routenoption OSRM oder Valhalla bei FOSSGIS Start und Ziel. Offline berechnet PrioCar die Route auf dem Gerät.',
                        CommuteMode.google when google =>
                          'Google erhält Standort und Ziel. Kosten pro Ziel möglich.',
                        CommuteMode.google =>
                          'Zuerst Google Maps in PrioCar einrichten.',
                        _ => 'Google erhält das Ziel.',
                      }),
                    ),
                ],
              ),
            ),
            if (external)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Fahrtanzeige vor Maps starten'),
                subtitle: const Text(
                  'GPS bleibt aktiv. Live-Daten können auf dem Sperrbildschirm erscheinen. Musik läuft weiter.',
                ),
                value: mode == CommuteMode.mapsWithTrip,
                onChanged: (v) => setState(
                  () => mode = v == true
                      ? CommuteMode.mapsWithTrip
                      : CommuteMode.maps,
                ),
              ),
            const SizedBox(height: 8),
            Text(
              'Startet künftig direkt. Ändern unter Fahrt & Daten → Kurzbefehle.',
              style: TextStyle(color: context.muted),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: mode == CommuteMode.google && !google
                  ? null
                  : () => Navigator.pop(context, mode),
              child: Text(
                widget.configure ? 'Speichern' : 'Bestätigen und starten',
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Abbrechen'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CommuteSettings extends StatelessWidget {
  const _CommuteSettings(this.drive);
  final Drive drive;

  Future<void> pin(BuildContext context, PlaceTag tag) async {
    try {
      if (await _commuteChannel.invokeMethod<bool>('pin', tag.name) == true) {
        return;
      }
    } on Exception {
      // Some launchers support dragging a dynamic shortcut only.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Halte das PrioCar-Symbol gedrückt und ziehe den Kurzbefehl auf den Startbildschirm.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kurzbefehle')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: drive.places,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Text(
              'Im Stand einrichten. Eine neue Adresse musst du erneut bestätigen.',
              style: TextStyle(color: context.muted),
            ),
            for (final tag in [PlaceTag.home, PlaceTag.work]) ...[
              const SizedBox(height: 16),
              GroupPanel(
                children: [
                  ListTile(
                    minVerticalPadding: 14,
                    title: Text(_shortcutTitle(tag)),
                    leading: Icon(_tagIcon(tag), color: context.accent),
                    subtitle: Text(
                      [
                        if (drive.places.tagged(tag) case final entry?)
                          entry.original.name,
                        if (drive.places.tagged(tag)?.commute case final mode?)
                          _modeTitle(mode)
                        else
                          'Einrichten',
                      ].join('\n'),
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => resolveCommute(
                      context,
                      drive,
                      tag,
                      configure: true,
                      current: () =>
                          context.mounted &&
                          ModalRoute.isCurrentOf(context) == true,
                    ),
                  ),
                  if (drive.places.tagged(tag)?.commute != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: OutlinedButton.icon(
                        onPressed: () => pin(context, tag),
                        icon: const Icon(Icons.add_to_home_screen),
                        label: const Text('Zum Startbildschirm hinzufügen'),
                      ),
                    ),
                ],
              ),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
              child: Text(
                'Adressen unter „Alle Orte & Verlauf“ ändern. Kurzbefehle enthalten weder Adresse noch eigenen Namen.',
                style: TextStyle(color: context.muted),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
