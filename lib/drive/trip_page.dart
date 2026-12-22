import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import 'drive.dart';

class TripPage extends StatefulWidget {
  const TripPage(this.drive, {super.key});
  final Drive drive;
  @override
  State<TripPage> createState() => _TripPageState();
}

class _TripPageState extends State<TripPage> with WidgetsBindingObserver {
  static const _channel = MethodChannel('priocar/device');
  Drive get d => widget.drive;
  Timer? timer;
  Uint8List? bytes;
  bool green = false, loading = false, changing = false;
  bool? _notificationsEnabled;
  int _notificationRequest = 0;
  Map<String, Object>? last;
  bool? lastLive;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    d.addListener(onChanged);
    refresh();
    _checkNotifications();
    timer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      refresh();
      // Some permission dialogs return without a lifecycle transition.
      if (timer.tick % 8 == 0) _checkNotifications();
    });
  }

  void onChanged() {
    if (!mounted) return;
    setState(() {
      if (!d.tripActive) _notificationsEnabled = null;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkNotifications();
  }

  Future<void> _checkNotifications() async {
    if (!mounted || !d.visible || !d.tripActive) return;
    final request = ++_notificationRequest;
    try {
      final enabled = await _channel.invokeMethod<bool>(
        'tripNotificationsEnabled',
      );
      if (!mounted || request != _notificationRequest || !d.tripActive) return;
      if (enabled != null && _notificationsEnabled != enabled) {
        setState(() => _notificationsEnabled = enabled);
      }
    } on Exception {
      // A detached activity cannot report permission status.
    }
  }

  Future<void> _openNotifications() async {
    try {
      if (await _channel.invokeMethod<bool>('openTripNotifications') == true) {
        return;
      }
    } on Exception {
      // Some Android variants only expose the app details page.
    }
    if (!mounted || !d.tripActive) return;
    try {
      if (await Geolocator.openAppSettings()) return;
    } on Exception {
      // Fall back to the manual path when there is no settings activity.
    }
    if (!mounted || !d.tripActive) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Android-Einstellungen → Apps → PrioCar → Benachrichtigungen',
        ),
      ),
    );
  }

  Map<String, Object> get example => {
    'signal': green ? 'green' : 'red',
    'seconds': green ? 14 : 18,
    'bound': green ? 'min' : 'max',
    'kmh': green ? 23 : 32,
    'metres': 240,
    'street': 'Amsinckstraße',
    'direction': 45.0,
  };

  Future<void> refresh() async {
    if (!d.visible || loading || !mounted) return;
    final isLive = d.tripActive;
    final frame = isLive ? d.panel : example;
    if (isLive == lastLive && mapEquals(last, frame)) return;
    loading = true;
    try {
      final image = await _channel.invokeMethod<Uint8List>('preview', frame);
      if (!mounted ||
          isLive != d.tripActive ||
          (!isLive && !mapEquals(frame, example))) {
        return;
      }
      setState(() {
        bytes = image;
        last = frame;
        lastLive = isLive;
      });
    } on Exception {
      if (mounted) {
        setState(() {
          last = null;
          bytes = null;
        });
      }
    } finally {
      loading = false;
    }
  }

  Future<void> toggle() async {
    if (changing) return;
    setState(() {
      changing = true;
      error = null;
      bytes = null;
      last = null;
    });
    if (d.tripActive) {
      d.stopTrip();
    } else {
      final ok = await d.startTrip();
      if (!mounted) return;
      if (ok) {
        _checkNotifications();
      } else {
        error =
            'Bitte GPS einschalten und PrioCar den genauen Standort erlauben.';
      }
    }
    if (!mounted) return;
    setState(() => changing = false);
    await refresh();
  }

  Future<void> media(bool play) async {
    final ok = await d.playCard(play);
    if (!mounted) return;
    setState(
      () => error = ok
          ? null
          : 'Die Fahrtanzeige startet noch. Bitte erneut versuchen.',
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    d.removeListener(onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = d.tripActive;
    return Scaffold(
      appBar: AppBar(title: const Text('Android Auto')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
          children: [
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 16),
              leading: Icon(
                Icons.navigation_rounded,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: const Text('PrioCar Navi · Vollbild'),
              subtitle: Text(
                d.projecting
                    ? 'Mit Android Auto verbunden'
                    : 'Im Auto öffnen · Einrichtung anzeigen',
              ),
              children: [
                const Text(
                  '1. Im Stand den genauen Standort erlauben und das Handy mit Android Auto verbinden. Das Hamburg-Beispiel und eine laufende Google-Navigation in PrioCar vorher beenden.\n\n'
                  '2. Im App-Menü des Autos PrioCar Navi öffnen. Die Karte folgt dir auch ohne Ziel. Für Abbiegehinweise „Ziel suchen“ wählen. Die Suche läuft über Photon, die Route über OSRM. Musik kann weiterlaufen.\n\n'
                  '3. Mit „Route beenden“ zur freien Fahrt zurückkehren. „Schließen“ beendet die Ansicht im Auto. Die Medienkarte ist unabhängig davon.\n\n'
                  'Fehlt PrioCar Navi? Android Auto verlangt für diese Ansicht eine vertrauenswürdige Installation, etwa über einen Google-Play-Test. „Unbekannte Quellen“ reicht für die Navigations-App nicht aus.',
                ),
                if (d.demo)
                  OutlinedButton.icon(
                    onPressed: () => d.startGps(ask: true),
                    icon: const Icon(Icons.my_location),
                    label: const Text('Beispiel beenden und GPS starten'),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              'Fahrtanzeige auf dem Handy',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              'Erlaube Benachrichtigungen, um aktuelle Werte auch ohne Auto zu sehen. Mit „Beenden“ in der Benachrichtigung stoppst du die Anzeige. Musik und Ansagen laufen weiter.',
            ),
            const SizedBox(height: 8),
            Text(
              'GPS und die gewählten Datenquellen bleiben aktiv. Live-Daten und aktivierte Blitzerhinweise können auf dem Sperrbildschirm und in der Mediensteuerung erscheinen.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: changing || d.demo ? null : toggle,
              icon: Icon(
                active ? Icons.stop_rounded : Icons.play_arrow_rounded,
              ),
              label: Text(
                active ? 'Fahrtanzeige beenden' : 'Fahrtanzeige starten',
              ),
            ),
            if (active && _notificationsEnabled == false)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.notifications_off_outlined),
                title: const Text('Benachrichtigungen gesperrt'),
                subtitle: Text(
                  'In Android freigeben',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                trailing: const Icon(Icons.open_in_new),
                onTap: _openNotifications,
              ),
            if (d.demo)
              const Text(
                'Beende zuerst das Hamburg-Beispiel. Simulierte Fahrtwerte werden nicht übertragen.',
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (!active && !d.demo && (d.needsSettings || d.needsService))
              TextButton.icon(
                onPressed: d.needsService
                    ? Geolocator.openLocationSettings
                    : Geolocator.openAppSettings,
                icon: const Icon(Icons.settings_outlined),
                label: Text(
                  d.needsService
                      ? 'GPS einschalten'
                      : 'Standortberechtigung ändern',
                ),
              ),
            const Divider(height: 30),
            Text(
              'Widget und Medienkarte',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              '„Medienkarte starten“ zeigt die Werte im Player auf dem Handy und in Android Auto. Die stumme Karte kann Musik und Ansagen unterbrechen. „Pause“ schließt nur die Karte. Die Benachrichtigung bleibt aktiv.',
            ),
            if (active)
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () => media(true),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Medienkarte starten'),
                  ),
                  TextButton.icon(
                    onPressed: () => media(false),
                    icon: const Icon(Icons.pause),
                    label: const Text('Pause'),
                  ),
                ],
              ),
            const SizedBox(height: 12),
            Text(
              active ? 'Fahrtanzeige · Live' : 'Vorschau · Beispieldaten',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 490),
                child: AspectRatio(
                  aspectRatio: 640 / 384,
                  child: bytes == null || changing || active != lastLive
                      ? const SizedBox()
                      : Image.memory(bytes!, gaplessPlayback: true),
                ),
              ),
            ),
            if (!active)
              Center(
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Rot')),
                    ButtonSegment(value: true, label: Text('Grün')),
                  ],
                  selected: {green},
                  onSelectionChanged: (v) {
                    setState(() => green = v.first);
                    refresh();
                  },
                ),
              ),
            const SizedBox(height: 12),
            const Text(
              'Im Auto das PrioCar-Widget wählen, sofern verfügbar. Für die Medienkarte in Android Auto PrioCar → Fahrt → Live-Anzeige öffnen und Play drücken.',
            ),
            const SizedBox(height: 12),
            const Text(
              'Der Punkt zeigt die zuletzt gemeldete Farbe. Die Zeiten sind geschätzt. Bei Grün zählt die Zeit bis Rot, das Mindesttempo gilt bis zum Beginn von Gelb. Bei Rot gilt das Höchsttempo bis zum geschätzten Grünbeginn. Nicht beschleunigen, um eine Ampel zu erreichen. Gold und ≈ markieren unsichere Schätzungen. Fehlen verwertbare Daten oder liegt das Tempo über der gewählten Obergrenze, erscheint ein Strich.',
            ),
            const SizedBox(height: 12),
            const Text(
              'Kameradaten erscheinen nur bei aktivierter Kameraanzeige. Die Richtung gilt für den überwachten Verkehr. In Deutschland vor der Fahrt ausschalten.',
            ),
          ],
        ),
      ),
    );
  }
}
