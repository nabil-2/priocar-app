import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:url_launcher/url_launcher.dart';

import '../maps_share/resolve.dart';
import 'design.dart';
import 'drive.dart';
import 'camera_feed.dart';
import 'coverage.dart';
import 'google_messages.dart';
import 'garage_page.dart';
import 'map.dart' show RoadMap;
import 'places.dart';
import 'reports_page.dart';
import 'routes_comparison.dart';
import 'trip_page.dart';
import 'route.dart';
import 'offline_page.dart';

export 'design.dart';

part 'google_settings.dart';
part 'route_options_page.dart';
part 'places_ui.dart';
part 'places_commute.dart';
part 'places_entrance.dart';

const credits = '© OpenStreetMap contributors';
const copyrightUrl = 'https://www.openstreetmap.org/copyright';
const fixUrl = 'https://www.openstreetmap.org/fixthemap';

Future<void> openLink(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    /* Optional browser. */
  }
}

class SearchPage extends StatefulWidget {
  final Drive drive;
  final String query;
  final PlaceTag? _assignment;
  const SearchPage(this.drive, {super.key, this.query = ''})
    : _assignment = null;
  const SearchPage._assign(this.drive, this._assignment) : query = '';
  @override
  State<SearchPage> createState() => _SearchState();
}

class _SearchState extends State<SearchPage> {
  late final text = TextEditingController(text: widget.query);
  final field = FocusNode();
  List<Place> results = [];
  bool busy = false;
  String? notice;
  int revision = 0;

  void changed(String _) {
    revision++;
    setState(() {
      busy = false;
      results = [];
      notice = null;
    });
  }

  Future<void> choose(Place place) async {
    final tag = widget._assignment;
    if (tag == null) {
      Navigator.pop(context, place);
      return;
    }
    if (busy) changed(text.text);
    if (await _editPlace(context, widget.drive, place, tag: tag) &&
        mounted &&
        ModalRoute.isCurrentOf(context) == true) {
      Navigator.pop(context);
    }
  }

  Future<void> manage() async {
    FocusScope.of(context).unfocus();
    if (busy) changed(text.text);
    final selected = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => _PlacesPage(widget.drive)),
    );
    if (mounted &&
        selected != null &&
        ModalRoute.isCurrentOf(context) == true) {
      await choose(selected);
    }
  }

  Future<void> search() async {
    final query = text.text.trim();
    if (busy || query.isEmpty) return;
    final ticket = ++revision;
    bool current() =>
        mounted &&
        ticket == revision &&
        ModalRoute.isCurrentOf(context) == true;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      results = [];
      notice = null;
    });
    try {
      var address = query;
      if (isMapInput(query)) {
        final parsed = await resolveMapsShare(query);
        if (!mounted || !current()) return;
        if (parsed == null) throw const FormatException();
        final place = parsed.waypoint;
        if (place != null) {
          await choose(
            Place(place.address ?? 'Google Maps', LatLng(place.lat, place.lon)),
          );
          return;
        }
        address = parsed.query!;
      }
      final found = await widget.drive.services.search(
        address,
        widget.drive.located ? widget.drive.here : null,
      );
      if (!current()) return;
      results = found;
      if (results.isEmpty) {
        notice = 'Keine Treffer. Ort oder Straße ergänzen.';
      }
    } on FormatException {
      if (current()) {
        notice = 'Kein eindeutiges Ziel im Link. Ort direkt in Maps teilen.';
      }
    } on RouteException catch (e) {
      if (current()) notice = e.message;
    } catch (_) {
      if (current()) notice = 'Suche nicht verfügbar';
    } finally {
      if (mounted && ticket == revision) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  @override
  void dispose() {
    field.dispose();
    text.dispose();
    super.dispose();
  }

  Widget _disclosure() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _SearchPrivacy(widget.drive.offlineMode),
      TextButton(
        onPressed: () => openLink(copyrightUrl),
        child: const Text(credits),
      ),
    ],
  );

  Widget _tips() => ExpansionTile(
    tilePadding: const EdgeInsets.symmetric(horizontal: 4),
    shape: const Border(),
    collapsedShape: const Border(),
    leading: const Icon(Icons.share_outlined, size: 20),
    title: const Text(
      'Aus Google Maps übernehmen',
      style: TextStyle(fontSize: 15),
    ),
    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          'Ort öffnen und „Teilen“ → „PrioCar“ wählen. In PrioCar kannst du auch einen Kartenpunkt gedrückt halten.',
          style: TextStyle(color: context.muted),
        ),
      ),
      if (!field.hasFocus && text.text.trim().isEmpty) _disclosure(),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final query = text.text.trim();
    final assigning = widget._assignment != null;
    final scale = MediaQuery.textScalerOf(context);
    final largeText = scale.scale(16) > 22;
    final wrapTitle = largeText && MediaQuery.sizeOf(context).width < 400;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: wrapTitle ? scale.scale(21) * 2.6 : null,
        title: Text(
          assigning
              ? '${_tagName(widget._assignment!)} festlegen'
              : 'Ziel wählen',
          maxLines: assigning || wrapTitle ? 2 : 1,
        ),
        actions: [
          if (!assigning && query.isNotEmpty)
            IconButton(
              tooltip: 'Orte verwalten',
              icon: const Icon(Icons.bookmarks_outlined),
              onPressed: manage,
            ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.drive.places, field]),
          builder: (context, _) => ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              TextField(
                controller: text,
                focusNode: field,
                autofocus:
                    widget.query.isNotEmpty ||
                    (assigning &&
                        !widget.drive.located &&
                        widget.drive.places.loaded &&
                        widget.drive.places.saved.isEmpty &&
                        widget.drive.places.recent.isEmpty),
                textInputAction: TextInputAction.search,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                onChanged: changed,
                onSubmitted: (_) => search(),
                decoration: InputDecoration(
                  labelText: largeText
                      ? 'Ziel'
                      : widget.drive.offlineMode
                      ? 'Offline · Ort oder Straße'
                      : assigning
                      ? 'Adresse, Koordinaten oder Maps-Link'
                      : 'Adresse, Ort oder Maps-Link',
                  suffixIcon: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (text.text.isNotEmpty)
                          IconButton(
                            onPressed: () {
                              text.clear();
                              changed('');
                            },
                            icon: const Icon(Icons.close),
                            tooltip: 'Eingabe löschen',
                          ),
                        IconButton.filled(
                          onPressed: busy || query.isEmpty ? null : search,
                          icon: const Icon(Icons.search),
                          tooltip: 'Suchen',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: LinearProgressIndicator(semanticsLabel: 'Suche läuft'),
                ),
              if (notice != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                    child: Text(notice!, style: TextStyle(color: context.gold)),
                  ),
                ),
              if (field.hasFocus || query.isNotEmpty) _disclosure(),
              if (!assigning && query.isEmpty && !widget.drive.demo) ...[
                if (widget.drive.resumeGoal case final goal?)
                  ListTile(
                    leading: Icon(Icons.route_outlined, color: context.accent),
                    title: Text(
                      widget.drive.places.displayName(goal),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: const Text('Route fortsetzen'),
                    onTap: () => choose(goal),
                    trailing: IconButton(
                      tooltip: 'Route verwerfen',
                      icon: const Icon(Icons.close),
                      onPressed: widget.drive.dismissResume,
                    ),
                  ),
                if (widget.drive.places.lastParking case final park?)
                  ListTile(
                    leading: Icon(
                      Icons.local_parking_rounded,
                      color: context.accent,
                    ),
                    title: Text(park.name),
                    subtitle: Text(
                      park.offlineDetail(
                        widget.drive.located ? widget.drive.here : null,
                      ),
                    ),
                    onTap: () => choose(park),
                    trailing: IconButton(
                      tooltip: 'Parkplatz löschen',
                      icon: const Icon(Icons.close),
                      onPressed: () => widget.drive.places.parkAt(null),
                    ),
                  ),
              ],
              ..._placeSuggestions(
                context,
                widget.drive,
                query: query,
                results: results,
                choose: choose,
                manage: manage,
                assigning: assigning,
              ),
              if (!assigning && results.isEmpty && !busy) _tips(),
            ],
          ),
        ),
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.d, {super.key});
  final Drive d;

  Future<void> toggle(BuildContext context, bool value) async {
    if (!value) {
      d.setWarnings(false);
      return;
    }
    final mode = await showDialog<CameraMode>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Blitzer einblenden?'),
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Wer in Deutschland fährt, darf Blitzerwarnungen nicht nutzen (§ 23 Abs. 1c StVO). Vor der Fahrt ausschalten.',
            ),
            const _Link(
              '§ 23 StVO',
              'https://www.gesetze-im-internet.de/stvo_2013/__23.html',
            ),
            if (d.supportsDirect) ...[
              const Text(
                'Nur Kameras von Blitzer.de. Der Dienst erhält GPS-Position, Tempo, Fahrtrichtung, App-Version und Installationskennung. Nur mit Erlaubnis nutzen.',
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, CameraMode.direct),
                child: const Text('Blitzer.de direkt'),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Feste Standorte. Android kann fehlende Straßennamen über die Kameraposition online ermitteln.',
              style: TextStyle(color: ctx.muted),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, CameraMode.offline),
              child: const Text('Nur Offline-Karte'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Abbrechen'),
          ),
        ],
      ),
    );
    if (mode != null && context.mounted) d.setWarnings(true, mode: mode);
  }

  Future<void> _selectCap(BuildContext context) async {
    final cap = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Obergrenze der Temposchätzung',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text(
                'PrioCar erkennt keine Tempolimits. Beachte Ampeln, Verkehr und Schilder. Nie für Grün beschleunigen.',
              ),
              const SizedBox(height: 12),
              for (final n in [20, 30, 40, 50, 60, 70])
                ListTile(
                  title: Text('$n km/h'),
                  selected: n == d.cap,
                  trailing: n == d.cap ? const Icon(Icons.check_rounded) : null,
                  onTap: () => Navigator.pop(ctx, n),
                ),
            ],
          ),
        ),
      ),
    );
    if (context.mounted && cap != null) d.setCap(cap);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Fahrt & Daten')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([d, d.reports.learning]),
        builder: (ctx, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            GroupPanel(
              children: [
                _SettingsLink(
                  Icons.dashboard_outlined,
                  'Android Auto',
                  (_) => TripPage(d),
                  detail: [
                    if (d.projecting) 'PrioCar Navi verbunden',
                    if (d.tripActive)
                      'Fahrtanzeige aktiv'
                    else
                      'Handy-Benachrichtigung & Medienkarte',
                  ].join(' · '),
                ),
                _SettingsLink(
                  Icons.navigation_outlined,
                  'Google Maps in PrioCar',
                  (_) => GoogleSettingsPage(d),
                  detail: _googleStatus(d),
                ),
                _SettingsLink(
                  Icons.alt_route_rounded,
                  'Routenoptionen',
                  (_) => RouteOptionsPage(d),
                  detail: d.routePreferences.summary,
                ),
                _SettingsLink(
                  Icons.shortcut_rounded,
                  'Kurzbefehle',
                  (_) => _CommuteSettings(d),
                  settings: CommuteLauncher.passiveSetup,
                ),
                _SettingsLink(
                  Icons.directions_car_outlined,
                  'Fahrzeug',
                  (_) => GaragePage(d),
                  detail: d.garage.car
                      ? '${d.garage.vehicle.label} · ${d.garage.paint.label}'
                      : d.garage.vehicle.label,
                ),
                _SettingsLink(
                  Icons.file_download_outlined,
                  'Offlinekarten',
                  (_) => OfflinePage(d),
                ),
              ],
            ),
            const SectionLabel('Ampeln'),
            GroupPanel(
              children: [
                SwitchListTile(
                  title: const Text('Live-Ampeln'),
                  subtitle: d.live && d.approach == null
                      ? Text(d.signalStatus)
                      : null,
                  value: d.live,
                  onChanged: d.setLive,
                ),
                SwitchListTile(
                  title: const Text('Ton bei Grün'),
                  subtitle: Text(
                    d.live
                        ? 'Nur im Stand · Ampel prüfen'
                        : 'Erfordert Live-Ampeln',
                  ),
                  value: d.greenChime,
                  onChanged: d.live || d.greenChime ? d.setGreenChime : null,
                ),
                ListTile(
                  title: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      const Text('Obergrenze der Temposchätzung'),
                      Text(
                        '${d.cap} km/h',
                        style: TextStyle(color: ctx.accent),
                      ),
                    ],
                  ),
                  trailing: const Icon(Icons.expand_more_rounded),
                  onTap: () => _selectCap(ctx),
                ),
                if (d.catalog case final catalog?)
                  _SettingsLink(
                    null,
                    'Abdeckung prüfen',
                    (_) => CoveragePage(catalog),
                  ),
              ],
            ),
            const _SettingsNote(
              'Keine Schilderkennung. Nie für Grün beschleunigen.',
            ),
            const SectionLabel('Kameras'),
            GroupPanel(
              children: [
                SwitchListTile(
                  title: const Text('Blitzer auf der Karte'),
                  subtitle: Text(
                    d.warnings
                        ? d.sourceStatus
                        : 'In Deutschland vor der Fahrt ausschalten',
                  ),
                  value: d.warnings,
                  onChanged: (v) => toggle(ctx, v),
                ),
                if (d.warnings) ...[
                  if (d.supportsDirect)
                    ListTile(
                      leading: Icon(Icons.sync_alt, color: ctx.accent),
                      title: const Text('Datenquelle wechseln'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => toggle(ctx, true),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(switch (d.cameraMode) {
                      CameraMode.direct =>
                        'Mobile Meldungen alle 5 Minuten, feste Standorte wöchentlich. Abruf in der App, in PrioCar Navi oder mit Fahrtanzeige. Ohne aktuelle Meldungen nur feste Standorte.',
                      CameraMode.offline =>
                        'OpenStreetMap kann Lücken oder Punkte der Gegenrichtung enthalten.',
                    }, style: TextStyle(color: ctx.muted)),
                  ),
                ],
              ],
            ),
            if (d.warnings)
              _SettingsNote(
                'In Deutschland vor der Fahrt ausschalten.',
                color: ctx.gold,
              ),
            const SectionLabel('Auswertung'),
            GroupPanel(
              children: [
                _SettingsLink(
                  Icons.insights_rounded,
                  'Fahrtrückblick',
                  (_) => ReportsPage(
                    d.reports,
                    routesComparison: RoutesComparison(d),
                  ),
                ),
                _SettingsLink(
                  Icons.timeline_rounded,
                  'Lernen auf diesem Gerät',
                  (_) => LearningPage(d.reports, catalog: d.catalog),
                  value: d.reports.learning.enabled ? 'Ein' : 'Aus',
                ),
              ],
            ),
            const SectionLabel('Hilfe & Datenschutz'),
            GroupPanel(
              children: [
                ListTile(
                  leading: Icon(
                    d.demo ? Icons.my_location : Icons.explore_outlined,
                    color: ctx.accent,
                  ),
                  title: Text(
                    d.demo ? 'Beispiel beenden' : 'Hamburg ausprobieren',
                  ),
                  subtitle: Text(
                    d.demo
                        ? 'Zurück zum GPS-Standort'
                        : '30 km/h simuliert · Beendet Route und Fahrtanzeige',
                  ),
                  onTap: () {
                    if (d.demo) {
                      d.startGps();
                    } else {
                      d.example();
                    }
                    Navigator.pop(ctx);
                  },
                ),
                _SettingsLink(
                  Icons.info_outline,
                  'Karte & Navigation',
                  (_) => const _DrivingGuide(),
                ),
                _SettingsLink(
                  Icons.privacy_tip_outlined,
                  'Standort & Dienste',
                  (_) => _DataSources(google: d.googleMap),
                  detail: 'Datenquellen & Lizenzen',
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _SettingsLink extends StatelessWidget {
  const _SettingsLink(
    this.icon,
    this.title,
    this.builder, {
    this.settings,
    this.detail,
    this.value,
  });
  final IconData? icon;
  final String title;
  final String? detail, value;
  final WidgetBuilder builder;
  final RouteSettings? settings;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: icon == null ? null : Icon(icon, color: context.accent),
    title: value == null
        ? Text(title)
        : Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              Text(title),
              Text(value!, style: TextStyle(color: context.accent)),
            ],
          ),
    subtitle: detail == null ? null : Text(detail!),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.push(
      context,
      MaterialPageRoute<void>(settings: settings, builder: builder),
    ),
  );
}

class _SettingsNote extends StatelessWidget {
  const _SettingsNote(this.text, {this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
    child: Text(text, style: TextStyle(color: color ?? context.muted)),
  );
}

class _DrivingGuide extends StatelessWidget {
  const _DrivingGuide();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Karte & Navigation')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: const [
          SectionLabel('Karte bedienen'),
          Text(
            'Tippe auf den Zielnamen, um die Routentasten ein- oder auszublenden. Das Fadenkreuz führt die Karte zurück zu deinem Standort. 2D zeigt Norden oben, 3D neigt die Karte auch im Stand.',
          ),
          SizedBox(height: 12),
          Text(
            'Wische mit zwei Fingern nach oben für mehr Neigung oder nach unten bis zur 2D-Ansicht. Beim Zoomen und Neigen folgt die Karte deinem Standort. Verschieben pausiert die Verfolgung. Über das Routensymbol siehst du die gesamte Route oder die Reststrecke. Der Pfeil bringt dich zur Fahransicht zurück.',
          ),
          SectionLabel('Ampelhinweise verstehen'),
          Text(
            'Bis 250 m vor einer eindeutigen Zufahrt zeigt PrioCar das letzte Signal. Es kann verzögert sein. Gold steht für unsichere Schätzungen, Grau für ein Vergleichstempo. Ø inkl. Halt zählt die Wartezeit mit.',
          ),
          SizedBox(height: 12),
          Text(
            'Stau und spontane Umschaltungen ändern die Prognose. Ampel, Verkehr und Tempolimits haben Vorrang. Nie für Grün beschleunigen.',
          ),
          SectionLabel('In Google Maps starten'),
          Text(
            'Die Maps-App berechnet die Route ohne eigenen API-Schlüssel. Für Hinweise im Hintergrund öffne den Pfeil neben „In Google Maps starten“ und wähle „Fahrtanzeige vor Maps starten“.',
          ),
        ],
      ),
    ),
  );
}

class _DataSources extends StatelessWidget {
  const _DataSources({required this.google});
  final bool google;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Standort & Dienste')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          const SectionLabel('Auf diesem Gerät'),
          const Text(
            'Mit PrioCar Navi oder aktiver Fahrtanzeige läuft GPS auch bei gesperrtem Handy. PrioCar speichert keine GPS-Spuren. Unter „Alle Orte & Verlauf“ kannst du den Zielverlauf pausieren und löschen.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Fahrtrückblick und Lernen speichern nur auf Wunsch Zusammenfassungen und Daten zu Zufahrten. Sie können Rückschlüsse auf deine Wege erlauben.',
          ),
          const SectionLabel('Online-Dienste'),
          Text(
            google
                ? 'Das Navigation SDK von Google lädt die Karte. Bei der Navigation erhält Google den genauen Standort und das Ziel.'
                : 'MapLibre lädt über OpenFreeMap die sichtbare Karte mit Daten aus OpenStreetMap.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Online erhält je nach Routenoption OSRM oder Valhalla bei FOSSGIS Start und Ziel. Photon erhält die Suche und ggf. die Umgebung. Offline berechnet BRouter die Route auf dem Gerät. Hamburg erhält bei aktiven Live-Ampeln die ID der angefragten Ampel.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Ziele aus Google Maps kannst du über „Teilen“ übernehmen. Google löst Maps-Kurzlinks auf und erhält bei der Übergabe an die Maps-App die Zielkoordinaten.',
          ),
          const SectionLabel('Datenquellen'),
          if (google) ...[
            const _Link(
              'Google Maps · Rechtliche Hinweise',
              'https://www.google.com/intl/de_de/help/legalnotices_maps/',
            ),
            const _Link(
              'Google Maps · Nutzungsbedingungen',
              'https://maps.google.com/help/terms_maps/',
            ),
            const _Link(
              'Google · Datenschutz',
              'https://policies.google.com/privacy',
            ),
          ] else ...[
            const _Link('OpenFreeMap', 'https://openfreemap.org/'),
            const _Link('© OpenMapTiles', 'https://openmaptiles.org/'),
            const _Link(
              'MapLibre Native · Lizenz',
              'https://github.com/maplibre/maplibre-native/blob/main/LICENSE.md',
            ),
          ],
          const _Link(credits, copyrightUrl),
          const _Link('Fehler in der Karte melden', fixUrl),
          const _Link(
            'Routing mit OSRM und Valhalla · FOSSGIS',
            'https://routing.openstreetmap.de/about.html',
          ),
          const _Link(
            'Offline-Routing · BRouter · MIT-Lizenz',
            'https://github.com/abrensch/brouter/blob/ddceb13809a78ed8e0305f6ccf7b9dfa9bef2b68/LICENSE',
          ),
          const _Link(
            'Ortssuche mit Photon · komoot',
            'https://photon.komoot.io/',
          ),
          const _Link(
            'Kamerapunkte · hvdwolf / SpeedAlert Databases',
            'https://github.com/hvdwolf/SpeedAlert_Databases',
          ),
          const _Link(
            'CC BY 4.0 · Koordinaten gerundet und zusammengeführt',
            'https://creativecommons.org/licenses/by/4.0/',
          ),
          const _Link(
            'Straßennamen · Geofabrik Hamburg · ODbL',
            'https://download.geofabrik.de/europe/germany/hamburg.html',
          ),
          const Text(
            'Freie und Hansestadt Hamburg, zuständige Behörde – Landesbetrieb Straßen, Brücken und Gewässer. Kfz-Fahrbeziehungen gefiltert, vereinfacht und mit Kreuzungsnamen verknüpft.',
          ),
          const _Link(
            'Traffic Lights Data Hamburg',
            'https://suche.transparenz.hamburg.de/dataset/traffic-lights-data-hamburg6',
          ),
          const _Link(
            'Lichtsignalanlagen Hamburg',
            'https://suche.transparenz.hamburg.de/dataset/lichtsignalanlagen-hamburg46',
          ),
          const _Link(
            'Datenlizenz Deutschland – Namensnennung 2.0',
            'https://www.govdata.de/dl-de/by-2-0',
          ),
          TextButton(
            onPressed: () =>
                showLicensePage(context: context, applicationName: 'PrioCar'),
            child: const Text('Softwarelizenzen'),
          ),
        ],
      ),
    ),
  );
}

class _Link extends StatelessWidget {
  const _Link(this.label, this.link);
  final String label, link;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    widthFactor: 1,
    child: TextButton(onPressed: () => openLink(link), child: Text(label)),
  );
}
