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
import 'map.dart' show RoadMap;
import 'places.dart';
import 'reports_page.dart';
import 'routes_comparison.dart';
import 'trip_page.dart';
import 'route.dart';

export 'design.dart';

part 'google_settings.dart';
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
        notice = 'Keine Online-Treffer. Ort oder Straße ergänzen.';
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
      const _SearchPrivacy(),
      TextButton(
        onPressed: () => openLink(copyrightUrl),
        child: const Text(credits),
      ),
    ],
  );

  Widget _tips() => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      children: [
        ExpansionTile(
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
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(
                'Ort in Google Maps öffnen und „Teilen“ → „PrioCar“ wählen.',
              ),
            ),
            if (!field.hasFocus && text.text.trim().isEmpty) _disclosure(),
          ],
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Row(
            children: [
              Icon(Icons.touch_app_outlined, size: 20, color: muted),
              SizedBox(width: 16),
              Expanded(
                child: Text(
                  'Auf der Karte einen Punkt gedrückt halten.',
                  style: TextStyle(color: muted),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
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
                autofocus: widget.query.isNotEmpty,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                onChanged: changed,
                onSubmitted: (_) => search(),
                decoration: InputDecoration(
                  labelText: largeText
                      ? 'Ziel'
                      : 'Adresse oder Google-Maps-Link',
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
                    child: Text(notice!, style: const TextStyle(color: gold)),
                  ),
                ),
              if (field.hasFocus || query.isNotEmpty) _disclosure(),
              ..._placeSuggestions(
                widget.drive,
                query: query,
                results: results,
                choose: choose,
                manage: manage,
                assigning: assigning,
              ),
              if (!assigning && results.isEmpty && !busy) _tips(),
              if (assigning && query.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 16, 4, 0),
                  child: Text(
                    'Adresse, Koordinaten oder Maps-Link eingeben.',
                    style: TextStyle(color: muted),
                  ),
                ),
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
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'In Deutschland dürfen Fahrzeugführende Blitzerwarnungen während der Fahrt nicht verwenden (§ 23 Abs. 1c StVO). Vor der Fahrt ausschalten.',
              ),
              if (d.supportsDirect) ...[
                const SizedBox(height: 18),
                const Text(
                  'Im Direktmodus zeigt PrioCar nur Kameras von Blitzer.de. Der Dienst erhält GPS-Position, Tempo, Fahrtrichtung, App-Version und eine Installationskennung. Nur mit Erlaubnis verwenden.',
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, CameraMode.direct),
                  child: const Text('Blitzer.de direkt'),
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                'Die Offline-Karte enthält feste Standorte. Android kann fehlende Straßennamen anhand der Kameraposition online ermitteln.',
                style: TextStyle(color: muted),
              ),
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, CameraMode.offline),
                child: const Text('Nur Offline-Karte'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Dash ergänzt die Offline-Karte um die aktuelle Meldung. Die Freigabe in Dash ist separat erforderlich.',
                style: TextStyle(color: muted),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, CameraMode.dash),
                child: const Text('Mit Blitzer.de Dash koppeln'),
              ),
            ],
          ),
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
                'PrioCar erkennt keine Tempolimits. Die Ampel vor Ort, Verkehrsregeln und Verkehr haben Vorrang. Nie für Grün beschleunigen.',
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
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            const SectionLabel('Navigation'),
            GroupPanel(
              children: [
                _SettingsLink(
                  Icons.dashboard_outlined,
                  'Android Auto',
                  [
                    if (d.projecting) 'PrioCar Navi verbunden',
                    if (d.tripActive)
                      'Fahrtanzeige am Handy aktiv'
                    else
                      'Handy-Benachrichtigung und Medienkarte',
                  ].join(' · '),
                  (_) => TripPage(d),
                ),
                _SettingsLink(
                  Icons.navigation_outlined,
                  'Google Maps in PrioCar',
                  _googleStatus(d),
                  (_) => GoogleSettingsPage(d),
                ),
                _SettingsLink(
                  Icons.shortcut_rounded,
                  'Kurzbefehle',
                  'Nach Hause oder zur Arbeit',
                  (_) => _CommuteSettings(d),
                  settings: CommuteLauncher.passiveSetup,
                ),
              ],
            ),
            const SectionLabel('Ampeln'),
            GroupPanel(
              children: [
                SwitchListTile(
                  title: const Text('Live-Ampeln'),
                  subtitle: const Text('Bei eindeutiger Zufahrt bis 250 m'),
                  value: d.live,
                  onChanged: d.setLive,
                ),
                SwitchListTile(
                  title: const Text('Ton bei Grün'),
                  subtitle: Text(
                    d.live
                        ? 'Nur im Stand bei neuem Grün. Ampel vor Ort prüfen.'
                        : 'Erfordert Live-Ampeln',
                  ),
                  value: d.greenChime,
                  onChanged: d.live || d.greenChime ? d.setGreenChime : null,
                ),
                ListTile(
                  title: const Text('Obergrenze der Temposchätzung'),
                  subtitle: Text(
                    '${d.cap} km/h · Keine Schilderkennung',
                    style: const TextStyle(color: accent),
                  ),
                  trailing: const Icon(Icons.expand_more_rounded),
                  onTap: () => _selectCap(ctx),
                ),
                if (d.catalog case final catalog?)
                  _SettingsLink(
                    Icons.map_outlined,
                    'Abdeckung prüfen',
                    '${catalog.area} und Grenzkreuzungen',
                    (_) => CoveragePage(catalog),
                  ),
              ],
            ),
            const _SettingsNote(
              'Nie für Grün beschleunigen. Die Ampel vor Ort hat Vorrang.',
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
                  ListTile(
                    leading: const Icon(Icons.sync_alt, color: accent),
                    title: const Text('Datenquelle wechseln'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => toggle(ctx, true),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(switch (d.cameraMode) {
                      CameraMode.direct =>
                        'Blitzer.de aktualisiert mobile Meldungen alle 5 Minuten und feste Standorte wöchentlich. Der Abruf läuft bei geöffneter App, in PrioCar Navi oder mit Fahrtanzeige. Ohne aktuelle Meldungen bleiben nur feste Standorte.',
                      CameraMode.offline =>
                        'Feste Standorte aus OpenStreetMap können fehlen oder für die Gegenrichtung gelten.',
                      CameraMode.dash =>
                        'In Dash ab Build 138 unter Einstellungen → Allgemein „Aktuellen Blitzer mit PrioCar teilen“ aktivieren. Beide Apps müssen gleich signiert sein.',
                    }, style: const TextStyle(color: muted)),
                  ),
                ],
              ],
            ),
            if (d.warnings)
              const _SettingsNote(
                'In Deutschland vor der Fahrt ausschalten.',
                color: gold,
              ),
            const _Link(
              '§ 23 StVO',
              'https://www.gesetze-im-internet.de/stvo_2013/__23.html',
            ),
            const SectionLabel('Auswertung'),
            GroupPanel(
              children: [
                _SettingsLink(
                  Icons.insights_rounded,
                  'Fahrtrückblick',
                  'Prognosen und Fahrzeiten vergleichen',
                  (_) => ReportsPage(
                    d.reports,
                    parked: () => d.parked,
                    routesComparison: RoutesComparison(d),
                  ),
                ),
                _SettingsLink(
                  Icons.timeline_rounded,
                  'Lernen auf diesem Gerät',
                  '${d.reports.learning.enabled ? 'Ein' : 'Aus'} · Häufige Zufahrten auswerten',
                  (_) => LearningPage(d.reports, catalog: d.catalog),
                ),
              ],
            ),
            const SectionLabel('Hilfe & Datenschutz'),
            GroupPanel(
              children: [
                ListTile(
                  leading: Icon(
                    d.demo ? Icons.my_location : Icons.explore_outlined,
                    color: accent,
                  ),
                  title: Text(
                    d.demo ? 'Beispiel beenden' : 'Hamburg ausprobieren',
                  ),
                  subtitle: Text(
                    d.demo
                        ? 'Zurück zum GPS-Standort'
                        : 'Simulierte Fahrt mit 30 km/h und echten Ampeldaten. Beendet Route und Fahrtanzeige.',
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
                  'Bedienung und Ampelhinweise',
                  (_) => const _DrivingGuide(),
                ),
                _SettingsLink(
                  Icons.privacy_tip_outlined,
                  'Standort & Dienste',
                  'Datenschutz, Datenquellen und Lizenzen',
                  (_) => _DataSources(google: d.googleMap),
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
    this.subtitle,
    this.builder, {
    this.settings,
  });
  final IconData icon;
  final String title, subtitle;
  final WidgetBuilder builder;
  final RouteSettings? settings;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: accent),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.push(
      context,
      MaterialPageRoute<void>(settings: settings, builder: builder),
    ),
  );
}

class _SettingsNote extends StatelessWidget {
  const _SettingsNote(this.text, {this.color = muted});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
    child: Text(text, style: TextStyle(color: color)),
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
            'Die Karte folgt deiner Fahrtrichtung. Verschiebe sie zum Erkunden und tippe auf das Fadenkreuz, um zurückzukehren. 2D richtet die Karte nach Norden aus, 3D zeigt die Fahransicht.',
          ),
          SectionLabel('Ampelhinweise verstehen'),
          Text(
            'Das letzte Signal kann verzögert sein. Gold und ≈ zeigen eine unsichere Schätzung. Grau zeigt ein Vergleichstempo ohne Grünprognose. Ø inkl. Halt rechnet die Wartezeit mit ein.',
          ),
          SizedBox(height: 12),
          Text(
            'Stau und spontane Umschaltungen können jede Prognose ändern. Beachte die Ampel vor Ort, den Verkehr und die Tempolimits. Nie für Grün beschleunigen.',
          ),
          SectionLabel('In Google Maps starten'),
          Text(
            'Die separate Google-Maps-App berechnet die Route selbst. Dafür brauchst du keinen eigenen API-Schlüssel. Für Hinweise im Hintergrund wähle beim Ziel „Fahrtanzeige vor Maps starten“.',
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
            'Für Standardrouten und das Hamburg-Beispiel erhält OSRM bei FOSSGIS Start und Ziel. Photon erhält die Suche und gegebenenfalls die Umgebung. Hamburg erhält die ID der angefragten Ampel.',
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
            'Routing mit OSRM · FOSSGIS',
            'https://routing.openstreetmap.de/about.html',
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
    child: TextButton(onPressed: () => openLink(link), child: Text(label)),
  );
}
