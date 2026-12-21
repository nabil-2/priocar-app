import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'drive/drive.dart';
import 'drive/camera_feed.dart';
import 'drive/map.dart';
import 'drive/route.dart';
import 'drive/sheets.dart';
import 'drive/signals.dart';
import 'maps_share/maps_share.dart';

void main() => runApp(const PrioCar());

class PrioCar extends StatelessWidget {
  const PrioCar({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PrioCar',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: ink,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: mint,
            brightness: Brightness.dark,
          ).copyWith(
            primary: mint,
            onPrimary: ink,
            surface: ink,
            surfaceContainerHighest: surface,
          ),
    ),
    home: const Dashboard(),
  );
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> with WidgetsBindingObserver {
  final d = Drive();
  late final StreamSubscription<MapsDestination?> incoming;
  Place? pending;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    d.start();
    incoming = MapsShare.destinations.listen(
      (dest) {
        if (!mounted) return;
        if (dest == null) {
          message('Kein eindeutiges Ziel. Bitte den Ort in Maps teilen.');
          return;
        }
        Navigator.popUntil(context, (route) => route.isFirst);
        final point = dest.waypoint;
        if (point != null) {
          choose(
            Place(point.address ?? 'Google Maps', LatLng(point.lat, point.lon)),
          );
        } else {
          search(dest.query!);
        }
      },
      onError: (_) {
        message('Maps-Link nicht erreichbar');
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) d.active(true);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      d.active(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    incoming.cancel();
    d.dispose();
    super.dispose();
  }

  void message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void choose(Place goal) {
    if (!mounted) return;
    setState(() {
      pending = goal;
    });
  }

  Future<void> start(Place goal) async {
    final problem = await d.navigate(goal);
    if (!mounted) return;
    if (problem != null) {
      message(problem);
    } else if (goal == pending) {
      setState(() => pending = null);
    }
  }

  Future<void> search([String query = '']) async {
    final goal = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => SearchPage(d, query: query)),
    );
    if (goal != null) choose(goal);
  }

  void gps() {
    if (d.needsSettings) {
      Geolocator.openAppSettings();
    } else if (d.needsService) {
      Geolocator.openLocationSettings();
    } else {
      d.startGps(ask: true);
    }
  }

  void settings() => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => SettingsPage(d)),
  );

  Widget header() => Padding(
    padding: const EdgeInsets.fromLTRB(14, 4, 4, 5),
    child: Row(
      children: [
        const Icon(Icons.navigation_rounded, color: mint, size: 23),
        const SizedBox(width: 5),
        const Text(
          'PrioCar',
          style: TextStyle(
            fontSize: 19,
            letterSpacing: -.6,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Material(
            color: surface,
            borderRadius: BorderRadius.circular(22),
            child: InkWell(
              onTap: search,
              borderRadius: BorderRadius.circular(22),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    const Icon(Icons.search_rounded, color: mint, size: 20),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        pending?.name ?? d.destination?.name ?? 'Ziel suchen',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: settings,
          icon: const Icon(Icons.tune),
          tooltip: 'Fahrt & Daten',
        ),
      ],
    ),
  );

  Widget detail(
    IconData icon,
    String title,
    String subtitle, {
    Color color = mint,
    Widget? action,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .11),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 23),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: color,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                subtitle,
                style: const TextStyle(color: muted, fontSize: 14),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        ?action,
      ],
    ),
  );

  Widget summary() {
    final signal = d.current;
    final a = d.approach;
    final phase = signal?.last.phase;
    final window = signal?.estimate(d.now);
    final speed = d.speed;
    final camera = d.warning;
    final path = d.progress;
    final status = !d.live
        ? 'Ampelanzeige ausgeschaltet'
        : d.catalogFailed
        ? 'Ampeldaten fehlen'
        : d.catalog == null
        ? 'Ampelkatalog wird geladen …'
        : !d.hasLocalSignal
        ? 'Keine Live-Ampeln in der Nähe'
        : d.heading == null
        ? 'Warte auf Fahrtrichtung'
        : 'Keine eindeutige Ampel voraus';
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (d.demo)
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'BEISPIEL  ·  Position simuliert',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: gold,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => d.startGps(ask: true),
                  child: const Text('Zum GPS'),
                ),
              ],
            ),
          if (!d.located) ...[
            detail(
              Icons.gps_fixed,
              d.location,
              'Freie Fahrt ohne Ziel oder Route mit Abbiegehinweisen',
            ),
            FilledButton.icon(
              onPressed: gps,
              icon: const Icon(Icons.near_me),
              label: Text(
                d.needsSettings || d.needsService
                    ? 'Einstellungen öffnen'
                    : 'Standort verwenden',
              ),
            ),
            TextButton(
              onPressed: d.example,
              child: const Text('Hamburg ausprobieren'),
            ),
          ],
          if (pending != null) ...[
            detail(
              Icons.place,
              pending!.name,
              '${pending!.point.latitude.toStringAsFixed(5)}, ${pending!.point.longitude.toStringAsFixed(5)}',
              action: IconButton(
                onPressed: () => setState(() => pending = null),
                tooltip: 'Verwerfen',
                icon: const Icon(Icons.close),
              ),
            ),
            const Text(
              'Start und Ziel gehen an OSRM / FOSSGIS.',
              style: TextStyle(color: muted, fontSize: 12),
            ),
            FilledButton(
              onPressed: d.working || !d.located ? null : () => start(pending!),
              child: Text(d.demo ? 'Beispielroute starten' : 'Route starten'),
            ),
          ],
          if (d.working) const LinearProgressIndicator(),
          if (d.destination != null && pending == null) ...[
            detail(
              turnIcon(path),
              path == null
                  ? 'Route pausiert'
                  : path.offRoute
                  ? 'Route verlassen'
                  : path.meters < 20
                  ? 'Ziel erreicht'
                  : '${meters(path.turnMeters)} · ${path.instruction}',
              path == null
                  ? d.destination!.name
                  : '${meters(path.meters)} bis ${d.destination!.name}',
              action: IconButton(
                onPressed: d.stopRoute,
                tooltip: 'Route beenden',
                icon: const Icon(Icons.close),
              ),
            ),
            if (path?.offRoute == true)
              FilledButton.tonal(
                onPressed: d.working ? null : () => start(d.destination!),
                child: const Text('Neu berechnen'),
              ),
          ],
          if (d.located && a == null && pending == null)
            detail(
              Icons.route_rounded,
              d.destination == null ? 'Freie Fahrt' : 'Ampeln',
              status,
            ),
          if (a != null) ...[
            detail(
              Icons.traffic_rounded,
              '${meters(a.meters)} · ${phase?.de ?? (d.signalError
                      ? 'Keine Live-Daten'
                      : d.history == null
                      ? 'Abruf …'
                      : 'Daten zu alt')}',
              a.lane.name,
              color: phaseColor(phase),
            ),
            Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(15),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (speed != null)
                    Text(
                      '≈ ${speed.label} km/h',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 29,
                        color: mint,
                      ),
                    ),
                  Text(
                    window == null
                        ? 'Keine verlässliche Temposchätzung'
                        : phase == Phase.red
                        ? 'Grün geschätzt in ${window.begin.difference(d.now).inSeconds.clamp(0, 160)}–${window.end.difference(d.now).inSeconds.clamp(0, 160)} s'
                        : 'Geschätztes Grünfenster noch ${window.end.difference(d.now).inSeconds.clamp(0, 160)} s',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (signal != null)
                    Text(
                      'Letzte Meldung vor ${d.now.difference(signal.last.when).inSeconds} s · Obergrenze ${d.cap}',
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Ampel vor Ort beachten. Nicht beschleunigen.',
                style: TextStyle(color: muted, fontSize: 13),
              ),
            ),
          ],
          if (d.warnings && d.located)
            if (camera != null)
              detail(
                camera.camera.mobile ? Icons.radar : Icons.camera_alt_rounded,
                '${meters(camera.meters)} · ${camera.camera.label}',
                '${d.street} · ${d.cameraSource(camera.camera)}',
                color: gold,
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Text(
                  d.cameraMode == CameraMode.direct
                      ? d.hasDirectData
                            ? '${d.sourceStatus} · ${d.nearby.length} im Umkreis'
                            : d.sourceStatus
                      : d.camerasFailed
                      ? 'Kamerakarte fehlt'
                      : 'Blitzer · ${d.nearby.length} im Umkreis von 1,8 km',
                  style: const TextStyle(color: gold),
                ),
              ),
          if (d.located &&
              !d.demo &&
              d.destination == null &&
              pending == null &&
              a == null)
            const Text(
              'Ziel in Google Maps teilen oder auf die Karte lange drücken.',
              style: TextStyle(color: muted),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: false,
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (ctx, _) => LayoutBuilder(
          builder: (_, box) {
            final wide = box.maxWidth > 610 && box.maxWidth > box.maxHeight;
            final map = RoadMap(
              d,
              choose,
              pending: pending,
              key: const ValueKey('road'),
            );
            if (wide) {
              return Row(
                children: [
                  Expanded(child: map),
                  SizedBox(
                    width: box.maxWidth * .44,
                    child: Column(
                      children: [
                        header(),
                        Expanded(child: summary()),
                      ],
                    ),
                  ),
                ],
              );
            }
            return Column(
              children: [
                header(),
                Expanded(child: map),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: box.maxHeight * .54),
                  child: summary(),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
