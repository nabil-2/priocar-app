import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import 'design.dart';
import 'drive.dart';
import 'vehicle_notices.dart';
import 'vehicle_probe_page.dart';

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
  final _vehicleTile = GlobalKey();
  bool _vehicleOpen = false;
  int _vehicleRequest = 0;
  int? _vehiclePending;
  Map<String, dynamic>? _vehicle;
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
      if (_vehicleOpen) _checkVehicle();
      // Some permission dialogs return without a lifecycle transition.
      if (timer.tick % 8 == 0) _checkNotifications();
    });
  }

  void onChanged() {
    if (!mounted) return;
    setState(() {
      if (!d.tripActive) _notificationsEnabled = null;
      if (d.demo || !d.visible) _clearVehicle();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkNotifications();
      if (_vehicleOpen) _checkVehicle();
    } else if (mounted && _vehicleOpen) {
      setState(_clearVehicle);
    }
  }

  void _clearVehicle() {
    _vehiclePending = null;
    _vehicle = null;
  }

  bool get _vehicleVisible {
    if (!mounted ||
        !_vehicleOpen ||
        d.demo ||
        !d.visible ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.isCurrentOf(context) == false) {
      return false;
    }
    final tile = _vehicleTile.currentContext?.findRenderObject();
    if (tile is! RenderBox || !tile.attached || !tile.hasSize) return false;
    final rect = tile.localToGlobal(Offset.zero) & tile.size;
    return rect.overlaps(Offset.zero & MediaQuery.sizeOf(context));
  }

  Future<void> _checkVehicle() async {
    if (_vehiclePending != null || !_vehicleVisible) return;
    final request = _vehiclePending = ++_vehicleRequest;
    Map<String, dynamic>? next;
    try {
      next = await _channel
          .invokeMapMethod<String, dynamic>('vehicleStatus')
          .timeout(const Duration(seconds: 1));
    } on Exception {
      // Location speed is independent of the optional vehicle interface.
    }
    if (!mounted || _vehiclePending != request) return;
    _vehiclePending = null;
    if (_vehicleVisible && !mapEquals(next, _vehicle)) {
      setState(() => _vehicle = next);
    }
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
        leading: Icon(Icons.navigation_outlined, color: context.accent),
        title: const Text('PrioCar Navi · Vollbild'),
        subtitle: d.projecting
            ? const Text('Mit Android Auto verbunden')
            : null,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '1. Hamburg-Beispiel beenden. Im Stand genauen Standort erlauben und Android Auto verbinden.',
          ),
          const SizedBox(height: 12),
          const Text(
            '2. Im Auto „PrioCar Navi“ öffnen. Die Karte folgt dir auch ohne Ziel. „Ziel suchen“ nutzt online Photon, für Routen je nach Einstellung OSRM oder Valhalla. Offline nutzt PrioCar die gespeicherten Karten.',
          ),
          const SizedBox(height: 12),
          const Text(
            '3. „Route beenden“ führt zur freien Fahrt. „Schließen“ beendet das Vollbild. Beides funktioniert unabhängig von der Medienkarte.',
          ),
          const SizedBox(height: 12),
          Text(
            'App fehlt? Android Auto verlangt eine vertrauenswürdige Installation, etwa über einen Google-Play-Test. „Unbekannte Quellen“ reicht nicht aus.',
            style: TextStyle(color: context.muted),
          ),
        ],
      ),
      const Divider(indent: 52),
      ExpansionTile(
        key: _vehicleTile,
        initiallyExpanded: _vehicleOpen,
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(Icons.speed_outlined, color: context.accent),
        title: const Text('Fahrzeugdaten'),
        subtitle: Text(switch (d.currentSpeedKmh) {
          _ when d.demo => 'Hamburg-Beispiel',
          null => 'Tempo nicht verfügbar',
          final speed =>
            '${speed.round()} km/h · ${d.usingVehicleSpeed ? "Fahrzeug" : "GPS"}',
        }),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        onExpansionChanged: (open) {
          setState(() {
            _vehicleOpen = open;
            _clearVehicle();
          });
          if (open) _checkVehicle();
        },
        children: _vehicleDetails(),
      ),
    ],
  );

  List<Widget> _vehicleDetails() {
    final label = TextStyle(color: context.muted);
    if (d.demo) {
      return [
        Text('Das Beispiel verwendet keine Fahrzeugdaten.', style: label),
      ];
    }
    Widget detail(String name, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        children: [
          Text(name, style: label),
          Text(value),
        ],
      ),
    );
    String? source(Object? value) => switch (value) {
      'can0' || 'can1' => 'SocketCAN · $value',
      'Android Auto' || 'Android Automotive' || 'USB' => value as String,
      _ => null,
    };
    final data = _vehicle;
    final backup = source(data?['speedSource']);
    final via = d.usingVehicleSpeed ? backup : null;
    final ports = <String>{
      if (data?['projected'] == true)
        'Android Auto'
      else if (data?['automotive'] == true)
        'Android Automotive',
      ?source(data?['can']),
    }..remove(via);
    final reverse = data?['reverse'];
    final night = data?['night'];
    final lamps = data?['lights'];
    final age = data?['speedAge'];
    final doors = data?['doors'],
        yaw = data?['yaw'],
        range = data?['range'],
        indicator = data?['indicators'];
    String sample(String reading, String key) {
      final ms = data?['${key}Age'];
      return ms is int && ms >= 0
          ? '$reading · ${ms < 1000 ? '$ms ms' : '${ms ~/ 1000} s'}'
          : reading;
    }

    return [
      if (d.usingVehicleSpeed)
        detail(
          'Tempoquelle',
          [
            via ?? 'Fahrzeug',
            if (age is int && age >= 0 && age < 2200) 'vor $age ms',
          ].join(' · '),
        ),
      if (ports.isNotEmpty) detail('Schnittstelle', ports.join(' · ')),
      if (range is num && range.isFinite && range >= 0 && range <= 3000000)
        detail('Reichweite', sample('${(range / 1000).floor()} km', 'range')),
      if (doors is int && doors >= 0 && doors <= 31)
        detail(
          'Türen',
          sample(
            doors == 0 ? 'Geschlossen' : '${openDoorNames(doors)} offen',
            'doors',
          ),
        ),
      if (indicator is int && indicator >= 0 && indicator <= 3)
        detail(
          'Blinker',
          sample(
            const ['Aus', 'Links', 'Rechts', 'Beide'][indicator],
            'indicators',
          ),
        ),
      if (yaw is num && yaw.isFinite && yaw.abs() <= 180)
        detail(
          'Drehrate',
          sample('${yaw.toStringAsFixed(1).replaceFirst('.', ',')} °/s', 'yaw'),
        ),
      if (reverse is bool)
        detail('Rückwärtsgang', reverse ? 'Eingelegt' : 'Nicht eingelegt'),
      if (night is bool) detail('Innenraum', night ? 'Dunkel' : 'Hell'),
      if (lamps is int && lamps >= 0 && lamps < 16)
        detail(
          'Leuchten',
          lamps == 0
              ? 'Aus'
              : [
                  if ((lamps & 3) == 3)
                    'Beide Blinker'
                  else if ((lamps & 1) != 0)
                    'Blinker links'
                  else if ((lamps & 2) != 0)
                    'Blinker rechts',
                  if ((lamps & 4) != 0) 'Bremslicht',
                  if ((lamps & 8) != 0) 'Abblendlicht',
                ].join(' · '),
        ),
      if (!d.speedKnown && backup != null)
        Text('Fahrzeugtempo verfügbar. Warte auf GPS.', style: label)
      else if (!d.usingVehicleSpeed && backup != null)
        detail('Alternative Tempoquelle', backup)
      else if (!d.usingVehicleSpeed &&
          reverse == null &&
          night == null &&
          lamps == null &&
          doors == null &&
          yaw == null &&
          indicator == null &&
          range == null)
        Text('Keine Fahrzeugdaten verfügbar.', style: label),
      OutlinedButton(
        onPressed: () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => VehicleProbePage(d)),
        ),
        child: const Text('Fahrzeugdaten prüfen'),
      ),
    ];
  }

  Widget _phone(bool active) => GroupPanel(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (d.demo) ...[
              Text(
                'Die Fahrtanzeige braucht GPS. Im Hamburg-Beispiel bleiben Online-Abfragen möglich.',
                style: TextStyle(color: context.gold),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => d.startGps(ask: true),
                icon: const Icon(Icons.my_location),
                label: const Text('Beispiel beenden und GPS starten'),
              ),
            ] else ...[
              Text(
                active
                    ? 'Zum Anzeigen der Grafik die Benachrichtigung aufklappen. „Beenden“ stoppt die Fahrtanzeige.'
                    : 'Auch ohne Auto siehst du Ampel und Blitzer als Kurztext. Aufgeklappt zeigt die Benachrichtigung die Live-Grafik. Musik kann weiterlaufen.',
              ),
              const SizedBox(height: 6),
              Text(
                'GPS und Datenquellen bleiben aktiv. Live-Werte und Blitzerhinweise können auf dem Sperrbildschirm und im Player erscheinen.',
                style: TextStyle(color: context.muted),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: changing ? null : toggle,
                icon: Icon(
                  active ? Icons.stop_rounded : Icons.notifications_outlined,
                ),
                label: Text(
                  active ? 'Fahrtanzeige beenden' : 'Fahrtanzeige starten',
                ),
              ),
            ],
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
            leading: Icon(
              Icons.notifications_off_outlined,
              color: context.gold,
            ),
            title: const Text('Benachrichtigungen gesperrt'),
            subtitle: Text(
              'In Android freigeben',
              style: TextStyle(color: context.accent),
            ),
            trailing: const Icon(Icons.open_in_new),
            onTap: _openNotifications,
          ),
        ),
    ],
  );

  Widget _media(bool active) => GroupPanel(
    children: [
      if (active) ...[
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            'Für die Live-Grafik bei laufender Musik kannst du die normale Benachrichtigung aufklappen. Die Medienkarte kann Musik und Ansagen unterbrechen. „Pause“ lässt Widget und Benachrichtigung aktiv.',
          ),
        ),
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
      ],
      ExpansionTile(
        key: const PageStorageKey('auto-media'),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(Icons.dashboard_outlined, color: context.accent),
        title: const Text('Anzeige im Auto einrichten'),
        subtitle: active ? null : const Text('Widget und Medienkarte'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!active) ...[
            const Text(
              'Starte zuerst die Fahrtanzeige. Die Medienkarte kann Musik und Ansagen unterbrechen. „Pause“ lässt Widget und Benachrichtigung aktiv.',
            ),
            const SizedBox(height: 10),
          ],
          const Text(
            'Im Auto das PrioCar-Widget wählen, falls verfügbar. Für die Medienkarte „PrioCar → Fahrt → Live-Anzeige“ öffnen und Play drücken. Die Karte erscheint auch im Player auf dem Handy.',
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
            const SizedBox(height: 12),
            _media(active),
            SectionLabel(
              active ? 'Medienkarte · Live' : 'Vorschau · Beispieldaten',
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
                      : Center(
                          child: Icon(
                            Icons.image_outlined,
                            color: context.muted,
                          ),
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
            Text(
              'Zeiten sind Schätzungen. Nie für Grün beschleunigen. Blitzerhinweise in Deutschland vor der Fahrt ausschalten.',
              style: TextStyle(color: context.muted),
            ),
            const ExpansionTile(
              tilePadding: EdgeInsets.zero,
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              title: Text('So liest du die Anzeige'),
              children: [
                Text(
                  'Der Punkt zeigt die letzte Meldung. Bei Grün zählt die Zeit bis Rot, das Mindesttempo gilt bis Gelbbeginn. Bei Rot gilt das Höchsttempo bis zum geschätzten Grünbeginn.',
                ),
                SizedBox(height: 12),
                Text(
                  'Gold und ≈ markieren Unsicherheit. Ein Strich erscheint etwa bei fehlenden Daten oder über der gewählten Obergrenze.',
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
