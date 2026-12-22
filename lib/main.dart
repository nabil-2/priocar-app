import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'drive/alternatives_page.dart';
import 'drive/dashboard_panel.dart';
import 'drive/drive.dart';
import 'drive/google_guidance.dart';
import 'drive/maneuver.dart';
import 'drive/map.dart';
import 'drive/places.dart';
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
    theme: driveTheme(),
    darkTheme: driveTheme(Brightness.dark),
    themeAnimationDuration: Duration.zero,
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
  late final CommuteLauncher _shortcuts;
  ({PlaceTag tag, int ticket, DateTime at})? _pendingShortcut;
  int _selection = 0;
  int _shareRequest = 0;
  MapsDestination? _afterGuidance;
  PhoneDestination? _selected;
  Place? get pending => _selected?.goal;
  bool _guidanceOpen = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _shortcuts = CommuteLauncher(_commute);
    d.places.addListener(_refreshArrival);
    incoming = MapsShare.incoming.listen(
      _receive,
      onError: (_) => message('Maps-Link nicht erreichbar'),
    );
  }

  Future<void> _commute(PlaceTag tag) async {
    if (!mounted) return;
    // Android can dispatch the launcher action in onPostResume before the
    // Flutter window has focus. Wait for this foreground transition only.
    if (!d.visible) {
      _pendingShortcut = (tag: tag, ticket: _selection, at: d.now);
      return;
    }
    _pendingShortcut = null;
    final busy =
        _guidanceOpen ||
        d.destination != null ||
        d.working ||
        d.demo ||
        _selected?.opening == true;
    if (!busy) {
      // Pinning can take the user straight to the launcher. Dismiss only the
      // two passive setup pages, never an editor, dialog or live navigation.
      Navigator.popUntil(
        context,
        (route) =>
            route.isFirst ||
            !identical(route.settings, CommuteLauncher.passiveSetup),
      );
    }
    if (busy || ModalRoute.of(context)?.isCurrent != true) {
      message('Bitte zuerst die aktuelle Ansicht oder Navigation beenden.');
      return;
    }
    final request = ++_selection;
    bool current() =>
        mounted &&
        request == _selection &&
        !d.demo &&
        d.destination == null &&
        !d.working &&
        !_guidanceOpen;
    final entry = await resolveCommute(context, d, tag, current: current);
    if (!mounted ||
        !current() ||
        entry == null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final mode = entry.commute;
    final goal = entry.defaultTarget;
    choose(goal);
    final selected = _selected!;
    if (mode == CommuteMode.maps || mode == CommuteMode.mapsWithTrip) {
      selected.tripBeforeMaps = mode == CommuteMode.mapsWithTrip;
      await _openMaps(selected);
      return;
    }
    if (mode == null) return;
    final ticket = _selection;
    // On cold start the phone may still be restoring the Google SDK or
    // acquiring its first fix. The preview stays available for cancellation.
    for (var n = 0; n < 60 && (!d.readyForRoute || d.googleBusy); n++) {
      if (!mounted ||
          ticket != _selection ||
          !d.visible ||
          d.needsSettings ||
          d.needsService) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (!mounted ||
        ticket != _selection ||
        !d.visible ||
        d.demo ||
        !d.readyForRoute ||
        d.destination != null ||
        d.working ||
        d.googleBusy ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final latest = d.places.tagged(tag);
    if (latest?.commute != mode ||
        latest?.original.point != entry.original.point ||
        latest?.defaultTarget.point != goal.point) {
      return;
    }
    if (mode == CommuteMode.google && !d.useGoogleRoute) {
      message('Google-Navigation zuerst unter Fahrt & Daten einrichten.');
      return;
    }
    await start(goal, forceStandard: mode == CommuteMode.standard);
  }

  Future<void> compare(PhoneDestination selected) async {
    if (!d.canCompare || _selected != selected || selected.opening) return;
    final origin = d.here!;
    final token = ++_selection;
    final initialRoute = d.route;
    final demo = d.demo;
    final choice = await Navigator.push<DriveRoute>(
      context,
      MaterialPageRoute(
        builder: (_) => AlternativesPage(d, origin, selected.goal),
      ),
    );
    if (!mounted ||
        choice == null ||
        token != _selection ||
        _selected != selected ||
        demo != d.demo ||
        !identical(initialRoute, d.route)) {
      return;
    }
    final error = await d.takeAlternative(
      selected.goal,
      choice,
      origin,
      countStart: !selected.used,
    );
    if (!mounted || token != _selection) return;
    if (error != null) {
      message(error);
    } else if (d.route == choice) {
      setState(() => _selected = null);
    }
  }

  Future<void> _openMaps(PhoneDestination selected) async {
    final ticket = _selection;
    final demo = d.demo;
    setState(() {});
    await selected.openMaps(
      context,
      stillCurrent: () =>
          mounted &&
          ticket == _selection &&
          _selected == selected &&
          d.demo == demo,
    );
    if (mounted && _selected == selected) setState(() {});
  }

  void _refreshArrival() {
    final current = pending;
    if (current == null || current.addressPoint == null || _guidanceOpen) {
      return;
    }
    final entry = d.places.find(current);
    if (entry?.entrance?.point == current.point) return;
    _switchArrival(
      entry?.atEntrance ??
          Place(current.originalName ?? current.name, current.addressPoint!),
    );
  }

  void _switchArrival(Place goal) {
    final current = _selected;
    if (!mounted || current == null || current.goal.point == goal.point) return;
    _selection++;
    d.cancelPhoneRequest();
    setState(() => _selected = current.withArrival(goal));
  }

  Future<void> _receive(String text) async {
    // A failed link must leave any open destination search usable.
    final request = ++_shareRequest;
    final ticket = _selection;
    MapsDestination? dest;
    try {
      dest = await MapsShare.resolve(text);
    } on Exception {
      // A malformed share must not replace the current destination.
    }
    if (!mounted || ticket != _selection || request != _shareRequest) return;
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
    if (state == AppLifecycleState.resumed) {
      d.active(true);
      final shortcut = _pendingShortcut;
      _pendingShortcut = null;
      if (shortcut != null && shortcut.ticket == _selection) {
        final age = d.now.difference(shortcut.at);
        if (!age.isNegative && age < const Duration(seconds: 3)) {
          unawaited(_commute(shortcut.tag));
        }
      }
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _pendingShortcut = null;
      d.active(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shortcuts.dispose();
    d.places.removeListener(_refreshArrival);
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
      _selected = goal == null ? null : PhoneDestination(d, goal);
    });
  }

  Future<void> start(Place goal, {bool forceStandard = false}) async {
    final selected = _selected;
    if (goal != (selected?.goal ?? d.destination)) return;
    if (d.googleBusy ||
        d.working ||
        _guidanceOpen ||
        selected?.opening == true) {
      return;
    }
    _selection++;
    if (!forceStandard && d.useGoogleRoute && selected != null) {
      _guidanceOpen = true;
      d.setGoogleGuidance(true);
      GuidanceResult? result;
      try {
        result = await Navigator.push<GuidanceResult>(
          context,
          MaterialPageRoute(builder: (_) => GoogleGuidance.preview(selected)),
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
        setState(() => _selected = null);
        _preview(next);
        return;
      }
      if (_selected != selected || result == null) return;
      if (result == GuidanceResult.done) {
        setState(() => _selected = null);
        return;
      }
      // Only a deliberate tap on "Standardroute berechnen" shares this
      // destination with the independent routing service.
    }
    final problem = selected == null || selected.used
        ? await d.continueRoute(goal)
        : await d.navigate(goal);
    if (!mounted) return;
    if (problem != null) {
      message(problem);
    } else if (selected != null &&
        selected == _selected &&
        d.destination == goal) {
      setState(() => _selected = null);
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
    if (d.demo) {
      // Service and permission state may have changed during simulation.
      d.startGps(ask: true);
    } else if (d.needsSettings) {
      Geolocator.openAppSettings();
    } else if (d.needsService) {
      Geolocator.openLocationSettings();
    } else {
      d.startGps(ask: true);
    }
  }

  void settings() {
    _selection++;
    Navigator.push(
      context,
      MaterialPageRoute(
        settings: CommuteLauncher.passiveSetup,
        builder: (_) => SettingsPage(d),
      ),
    );
  }

  Widget summary(bool wide, bool demoOnMap) {
    final selection = _selected;
    final canDrive = d.located;
    final approach = d.approach;
    final showWarnings = canDrive && d.warnings;
    return SingleChildScrollView(
      primary: false,
      key: ObjectKey(selection),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (d.demo && !demoOnMap) SimulationBar(onGps: gps),
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              selection == null && !canDrive ? 20 : 10,
              16,
              8,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showWarnings && d.warning != null) ...[
                  CameraNotice(d),
                  const SizedBox(height: 5),
                ],
                if (selection != null)
                  DestinationPanel(
                    selection,
                    onDismiss: () => choose(null),
                    onSwitch: _switchArrival,
                    onStart: () => start(selection.goal),
                    onCompare: () => compare(selection),
                    onMaps: () => _openMaps(selection),
                    onGps: gps,
                  )
                else if (!canDrive)
                  LocationPrompt(d, onGps: gps)
                else if (approach == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Icon(
                          Icons.navigation_rounded,
                          color: context.accent,
                          size: 25,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Freie Fahrt',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 18,
                                ),
                              ),
                              Text(
                                signalStatus(d),
                                style: TextStyle(
                                  color: context.muted,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (canDrive &&
                    approach != null &&
                    (selection == null || !d.parked)) ...[
                  if (selection != null) const Divider(height: 16),
                  SignalSummary(
                    d,
                    freeDrive: true,
                    expanded: wide && MediaQuery.sizeOf(context).height >= 450,
                  ),
                ],
                if (selection == null && showWarnings && d.warning == null)
                  CameraNotice(d),
                if (selection == null && d.working)
                  const LinearProgressIndicator(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _selected == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && _selected != null) choose(null);
    },
    child: Scaffold(
      backgroundColor: context.panel,
      resizeToAvoidBottomInset: false,
      body: ListenableBuilder(
        listenable: d,
        builder: (context, _) => LayoutBuilder(
          builder: (context, bounds) {
            final goal = pending == null ? d.destination : null;
            final safe = MediaQuery.paddingOf(context);
            final wide = DriveLayout.sideBySide(
              BoxConstraints.tight(safe.deflateSize(bounds.biggest)),
            );
            final floating = goal == null && !wide;
            // Keep simulated positioning clear without dedicating a permanent
            // strip to it on phones with enough space around the map marker.
            final demoOnMap =
                d.demo &&
                !wide &&
                bounds.maxWidth >= 350 &&
                bounds.maxHeight >= 690 &&
                MediaQuery.textScalerOf(context).scale(14) < 20;
            final bar = MapSearch(
              hasSelection: pending != null,
              floating: floating,
              onSearch: search,
              onSettings: settings,
            );
            final layout = DriveLayout(
              wide: wide,
              navigating: goal != null,
              map: RoadMap(
                d,
                choose,
                pending: pending,
                toolbar: floating ? bar : null,
                badge: demoOnMap ? DemoBadge(onGps: gps) : null,
                key: ValueKey(d.googleMap ? 'google' : 'road'),
              ),
              header: goal != null
                  ? ManeuverBanner(
                      path: d.located ? d.progress : null,
                      destination: d.places.displayName(goal),
                      location: d.location,
                    )
                  : floating
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                      child: SizedBox(height: 52, child: bar),
                    ),
              panel: (wide) => goal == null
                  ? summary(wide, demoOnMap)
                  : NavigationSummary(
                      d,
                      wide: wide,
                      demoOnMap: demoOnMap,
                      onSearch: search,
                      onSettings: settings,
                      onMaps: () => openGoogleMaps(context, goal),
                      onGps: gps,
                      onRetry: () => start(goal),
                    ),
            );
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value:
                  (context.night || (goal != null && !wide)
                          ? SystemUiOverlayStyle.light
                          : SystemUiOverlayStyle.dark)
                      .copyWith(
                        statusBarColor: Colors.transparent,
                        systemNavigationBarColor: context.panel,
                        systemNavigationBarIconBrightness: context.night
                            ? Brightness.light
                            : Brightness.dark,
                      ),
              child: SafeArea(top: wide, child: layout),
            );
          },
        ),
      ),
    ),
  );
}
