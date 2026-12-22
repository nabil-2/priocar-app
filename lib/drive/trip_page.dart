import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import 'design.dart';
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

  Widget _fullScreen() => GroupPanel(
    children: [
      ExpansionTile(
        key: const PageStorageKey('auto-setup'),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const Icon(Icons.navigation_outlined, color: accent),
        title: const Text('PrioCar Navi · Vollbild'),
        subtitle: Text(
          d.projecting ? 'Mit Android Auto verbunden' : 'Einrichtung im Auto',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '1. Im Stand den genauen Standort erlauben und das Handy mit Android Auto verbinden. Das Hamburg-Beispiel und die Google-Navigation in PrioCar vorher beenden.',
          ),
          const SizedBox(height: 12),
          const Text(
            '2. Im App-Menü des Autos „PrioCar Navi“ öffnen. Die Karte folgt dir auch ohne Ziel. „Ziel suchen“ nutzt Photon für die Suche und OSRM für die Route.',
          ),
          const SizedBox(height: 12),
          const Text(
            '3. „Route beenden“ führt zur freien Fahrt zurück. „Schließen“ beendet die Ansicht. Fahrtanzeige und Medienkarte sind dafür nicht erforderlich.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Fehlt die App im Auto? Für das Vollbild verlangt Android Auto eine vertrauenswürdige Installation, etwa über einen Google-Play-Test. „Unbekannte Quellen“ reicht dafür nicht aus.',
            style: TextStyle(color: muted),
          ),
        ],
      ),
    ],
  );

  Widget _phone(bool active) => GroupPanel(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Erlaube Benachrichtigungen für Live-Werte auch ohne Auto. Musik und Ansagen laufen weiter. „Beenden“ stoppt die Anzeige.',
            ),
            const SizedBox(height: 8),
            const Text(
              'GPS und Datenquellen bleiben aktiv. Live-Werte und aktivierte Blitzerhinweise können auf dem Sperrbildschirm und in der Mediensteuerung erscheinen.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 16),
            if (d.demo) ...[
              const Text(
                'Die Fahrtanzeige braucht GPS. Im Hamburg-Beispiel bleiben Online-Abfragen möglich.',
                style: TextStyle(color: gold),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => d.startGps(ask: true),
                icon: const Icon(Icons.my_location),
                label: const Text('Beispiel beenden und GPS starten'),
              ),
            ] else
              FilledButton.icon(
                onPressed: changing ? null : toggle,
                icon: Icon(
                  active ? Icons.stop_rounded : Icons.notifications_outlined,
                ),
                label: Text(
                  active ? 'Fahrtanzeige beenden' : 'Fahrtanzeige starten',
                ),
              ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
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
          ],
        ),
      ),
      if (active && _notificationsEnabled == false)
        Semantics(
          liveRegion: true,
          child: ListTile(
            leading: const Icon(Icons.notifications_off_outlined, color: gold),
            title: const Text('Benachrichtigungen gesperrt'),
            subtitle: const Text(
              'In Android freigeben',
              style: TextStyle(color: accent),
            ),
            trailing: const Icon(Icons.open_in_new),
            onTap: _openNotifications,
          ),
        ),
    ],
  );

  Widget _media(bool active) => GroupPanel(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(
          active
              ? 'Die Medienkarte erscheint im Player auf dem Handy und im Auto. Sie kann Musik und Ansagen unterbrechen. „Pause“ schließt nur die Karte.'
              : 'Starte zuerst die Fahrtanzeige. Die Medienkarte im Player kann Musik und Ansagen unterbrechen. „Pause“ lässt die Benachrichtigung aktiv.',
        ),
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
      const ExpansionTile(
        key: PageStorageKey('auto-media'),
        shape: Border(),
        collapsedShape: Border(),
        title: Text('Anzeige im Auto einrichten'),
        childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Text(
            'Wähle das PrioCar-Widget, sofern es verfügbar ist. Für die Medienkarte in Android Auto „PrioCar → Fahrt → Live-Anzeige“ öffnen und Play drücken. „Pause“ lässt Widget und Benachrichtigung aktiv.',
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final active = d.tripActive;
    final showPreview =
        bytes != null &&
        !changing &&
        active == lastLive &&
        (active || mapEquals(last, example));
    return Scaffold(
      appBar: AppBar(title: const Text('Android Auto')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _fullScreen(),
            const SectionLabel('Fahrtanzeige auf dem Handy'),
            _phone(active),
            const SectionLabel('Widget und Medienkarte'),
            _media(active),
            SectionLabel(
              active ? 'Fahrtanzeige · Live' : 'Vorschau · Beispieldaten',
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 490),
                child: AspectRatio(
                  aspectRatio: 640 / 384,
                  child: showPreview
                      ? Image.memory(
                          bytes!,
                          gaplessPlayback: true,
                          semanticLabel: active
                              ? 'Live-Anzeige der Medienkarte'
                              : green
                              ? 'Beispiel bei Grün. Noch 14 Sekunden, mindestens 23 km/h.'
                              : 'Beispiel bei Rot. Noch 18 Sekunden, höchstens 32 km/h.',
                        )
                      : const Center(
                          child: Icon(Icons.image_outlined, color: muted),
                        ),
                ),
              ),
            ),
            if (!active) ...[
              const SizedBox(height: 8),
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
            ],
            const SizedBox(height: 16),
            const Text(
              'Zeiten sind geschätzt. Nie für Grün beschleunigen. Blitzerhinweise in Deutschland vor der Fahrt ausschalten.',
              style: TextStyle(color: muted),
            ),
            const ExpansionTile(
              tilePadding: EdgeInsets.zero,
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              title: Text('So liest du die Anzeige'),
              children: [
                Text(
                  'Der Punkt zeigt die zuletzt gemeldete Farbe. Bei Grün läuft der Countdown bis Rot. Das Mindesttempo gilt bis Gelbbeginn. Bei Rot gilt das Höchsttempo bis zum geschätzten Grünbeginn.',
                ),
                SizedBox(height: 12),
                Text(
                  'Gold und ≈ markieren unsichere Schätzungen. Ein Strich erscheint etwa bei fehlenden Daten oder oberhalb deiner gewählten Obergrenze.',
                ),
                SizedBox(height: 12),
                Text(
                  'Kameradaten erscheinen nur bei aktivierter Kameraanzeige. Die Richtung gilt für den überwachten Verkehr.',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
