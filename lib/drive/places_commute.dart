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
        padding: const EdgeInsets.all(20),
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
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            for (final option in [
              CommuteMode.standard,
              CommuteMode.google,
              CommuteMode.maps,
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: option != CommuteMode.google || google,
                leading: Icon(
                  (option == CommuteMode.maps ? external : mode == option)
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(_modeTitle(option)),
                subtitle: Text(switch (option) {
                  CommuteMode.standard =>
                    'Start und Ziel gehen an OSRM / FOSSGIS.',
                  CommuteMode.google when google =>
                    'Standort und Ziel gehen an Google. Kosten pro Ziel möglich.',
                  CommuteMode.google =>
                    'Zuerst Google Maps in PrioCar einrichten.',
                  _ => 'Google erhält den Zielpunkt und berechnet die Route.',
                }),
                onTap: () => setState(() => mode = option),
              ),
            if (external)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Fahrtanzeige vor Maps starten'),
                subtitle: const Text(
                  'GPS bleibt aktiv. Live-Daten können auf dem Sperrbildschirm erscheinen. Die Musik läuft weiter.',
                ),
                value: mode == CommuteMode.mapsWithTrip,
                onChanged: (v) => setState(
                  () => mode = v == true
                      ? CommuteMode.mapsWithTrip
                      : CommuteMode.maps,
                ),
              ),
            const SizedBox(height: 8),
            const Text(
              'Beim nächsten Aufruf startet dieser Weg direkt. Änderungen unter Fahrt & Daten → Kurzbefehle.',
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
          padding: const EdgeInsets.all(18),
          children: [
            const Text(
              'Lege im Stand für jedes Ziel fest, wie du navigieren möchtest. Bei einer neuen Adresse fragt PrioCar vor dem nächsten Start nach.',
            ),
            for (final tag in [PlaceTag.home, PlaceTag.work]) ...[
              const Divider(height: 32),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_shortcutTitle(tag)),
                leading: Icon(_tagIcon(tag), color: mint),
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
                OutlinedButton.icon(
                  onPressed: () => pin(context, tag),
                  icon: const Icon(Icons.add_to_home_screen),
                  label: const Text('Zum Startbildschirm hinzufügen'),
                ),
            ],
            const Divider(height: 32),
            const Text(
              'Adressen bearbeitest du unter Ziel suchen → Alle Orte & Verlauf. Die Kurzbefehle enthalten weder Adresse noch eigenen Namen.',
            ),
          ],
        ),
      ),
    ),
  );
}
