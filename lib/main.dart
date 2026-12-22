import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'drive/drive.dart';
import 'drive/google_guidance.dart';
import 'drive/maneuver.dart';
import 'drive/map.dart';
import 'drive/route.dart';
import 'drive/sheets.dart';
import 'maps_share/maps_share.dart';

// Both Android Auto and the handset can be the first client. Only attach
// Flutter views when an Activity has installed the phone platform views.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('priocar/phone');
  final drive = Drive();
  bool? showing;
  void show(bool present) {
    if (showing == present) return;
    showing = present;
    if (present) {
      if (!drive.googleBusy) unawaited(drive.configureGoogle('status'));
      drive.active(true);
      runApp(PrioCar(drive, key: UniqueKey()));
    } else {
      drive.phoneDetached();
      if (WidgetsBinding.instance.rootElement != null) {
        runApp(const SizedBox.shrink());
      }
    }
  }

  channel.setMethodCallHandler((call) async {
    if (call.method == 'visible') show(call.arguments == true);
  });
  unawaited(drive.start());
  try {
    final attached = await channel.invokeMethod<bool>('ready');
    if (showing == null) show(attached == true);
  } on MissingPluginException {
    show(true);
  }
}

class PrioCar extends StatelessWidget {
  const PrioCar(this.drive, {super.key});
  final Drive drive;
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
    home: Dashboard(drive),
  );
}

class Dashboard extends StatefulWidget {
  const Dashboard(this.drive, {super.key});
  final Drive drive;
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> with WidgetsBindingObserver {
  Drive get d => widget.drive;
  late final StreamSubscription<String> incoming;
  int _selection = 0;
  MapsDestination? _afterGuidance;
  Place? pending;
  bool _guidanceOpen = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    incoming = MapsShare.incoming.listen(
      _receive,
      onError: (_) => message('Maps-Link nicht erreichbar'),
    );
  }

  Future<void> _receive(String text) async {
    final ticket = ++_selection;
    MapsDestination? dest;
    try {
      dest = await MapsShare.resolve(text);
    } on Exception {
      // A malformed share must not replace the current destination.
    }
    if (!mounted || ticket != _selection) return;
    if (dest == null) {
      message('Kein eindeutiges Ziel. Bitte den Ort in Maps teilen.');
      return;
    }
    if (_guidanceOpen) {
      // Never terminate live guidance as a side effect of a share intent.
      _afterGuidance = dest;
      message('Neues Ziel vorgemerkt. Zuerst die Navigation beenden.');
      return;
    }
    _preview(dest);
  }

  void _preview(MapsDestination dest) {
    Navigator.popUntil(context, (route) => route.isFirst);
    final point = dest.waypoint;
    if (point != null) {
      choose(
        Place(point.address ?? 'Google Maps', LatLng(point.lat, point.lon)),
      );
    } else {
      unawaited(search(dest.query!));
    }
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
    super.dispose();
  }

  void message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void choose(Place? goal) {
    if (!mounted) return;
    _selection++;
    d.cancelPhoneRequest();
    setState(() {
      pending = goal;
    });
  }

  Future<void> start(Place goal) async {
    if (d.googleBusy || d.working || _guidanceOpen) return;
    _selection++;
    if (d.useGoogleRoute) {
      _guidanceOpen = true;
      d.setGoogleGuidance(true);
      GuidanceResult? result;
      try {
        result = await Navigator.push<GuidanceResult>(
          context,
          MaterialPageRoute(builder: (_) => GoogleGuidance(d, goal)),
        );
      } finally {
        d.setGoogleGuidance(false);
        _guidanceOpen = false;
      }
      if (!mounted) return;
      d.guidancePath(null);
      final next = _afterGuidance;
      _afterGuidance = null;
      if (next != null) {
        setState(() => pending = null);
        _preview(next);
        return;
      }
      if (pending != goal || result == null) return;
      if (result == GuidanceResult.done) {
        setState(() => pending = null);
        return;
      }
      // Only a deliberate tap on "Standardroute berechnen" shares this
      // destination with the independent routing service.
    }
    final problem = await d.navigate(goal);
    if (!mounted) return;
    if (problem != null) {
      message(problem);
    } else if (goal == pending && d.destination == goal) {
      setState(() => pending = null);
    }
  }

  Future<void> search([String query = '']) async {
    final ticket = ++_selection;
    final goal = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => SearchPage(d, query: query)),
    );
    if (goal != null && ticket == _selection) choose(goal);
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

  void settings() {
    _selection++;
    Navigator.push(context, MaterialPageRoute(builder: (_) => SettingsPage(d)));
  }

  Widget header() => Padding(
    padding: const EdgeInsets.fromLTRB(14, 4, 4, 5),
    child: LayoutBuilder(
      builder: (context, box) {
        final brand =
            box.maxWidth >=
            195 + MediaQuery.textScalerOf(context).scale(19) * 4;
        return Row(
          children: [
            if (brand) ...[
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
            ],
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
                            pending?.name ??
                                d.destination?.name ??
                                'Ziel suchen',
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
        );
      },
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
    final estimate = d.phoneEstimate;
    final speed = estimate.displayedSpeed;
    final camera = d.warning;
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
                onPressed: () => choose(null),
                tooltip: 'Verwerfen',
                icon: const Icon(Icons.close),
              ),
            ),
            Text(
              d.googleMap
                  ? 'Google Navigation · Standort und Ziel gehen an Google. Routenanfragen können Kosten verursachen.'
                  : 'Start und Ziel gehen an OSRM / FOSSGIS.',
              style: const TextStyle(color: muted, fontSize: 12),
            ),
            FilledButton(
              onPressed: d.working || d.googleBusy || !d.located
                  ? null
                  : () => start(pending!),
              child: Text(
                d.demo
                    ? 'Beispielroute starten'
                    : d.googleMap
                    ? 'Google-Navigation starten'
                    : 'Route starten',
              ),
            ),
            OutlinedButton.icon(
              onPressed: d.working
                  ? null
                  : () => openGoogleMaps(context, pending!),
              icon: const Icon(Icons.open_in_new_rounded, size: 19),
              label: const Text('In Google Maps starten'),
            ),
          ],
          if (d.working) const LinearProgressIndicator(),
          if (d.located && a == null && pending == null)
            detail(Icons.route_rounded, 'Freie Fahrt', signalStatus(d)),
          if (a != null) ...[
            detail(
              Icons.traffic_rounded,
              '${meters(a.meters)} · ${phaseLabel(d, phase)}',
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
                      speed,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 29,
                        color: estimate.speedColor,
                      ),
                    ),
                  estimate.detailText,
                  if (signal != null)
                    Text(
                      'Letzte Meldung vor ${d.now.difference(signal.last.when).inSeconds} s · Obergrenze ${d.cap}',
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: estimate.caution,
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
                  cameraStatus(d),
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
        builder: (ctx, _) {
          final goal = pending == null ? d.destination : null;
          return DriveLayout(
            navigating: goal != null,
            map: RoadMap(
              d,
              choose,
              pending: pending,
              key: ValueKey(d.googleMap ? 'google' : 'road'),
            ),
            header: goal == null
                ? header()
                : ManeuverBanner(
                    path: d.located ? d.progress : null,
                    destination: goal.name,
                    location: d.location,
                  ),
            panel: (wide) => goal == null
                ? summary()
                : NavigationSummary(
                    d,
                    wide: wide,
                    onSearch: search,
                    onSettings: settings,
                    onMaps: () => openGoogleMaps(context, goal),
                    onGps: gps,
                    onRetry: () => start(goal),
                  ),
          );
        },
      ),
    ),
  );
}
