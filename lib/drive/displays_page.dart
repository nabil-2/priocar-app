import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'camera_marker.dart';
import 'design.dart';
import 'drive.dart';

class DisplaysPage extends StatefulWidget {
  const DisplaysPage(this.drive, {super.key});
  final Drive drive;
  @override
  State<DisplaysPage> createState() => _DisplaysPageState();
}

class _DisplaysPageState extends State<DisplaysPage>
    with WidgetsBindingObserver {
  static const channel = MethodChannel('priocar/device');
  Map<String, bool>? state;
  Drive get d => widget.drive;
  DrivingDisplays get prefs => d.displays;
  int ticket = 0;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      d.displays.permissionsChanged();
      refresh();
    }
  }

  Future<void> refresh() async {
    final current = ++ticket;
    Map<String, bool>? data;
    try {
      data = await channel.invokeMapMethod<String, bool>('displayStatus');
    } on PlatformException {
      // Android can be detaching the activity.
    } on MissingPluginException {
      // No phone surface when only the car is attached.
    }
    if (mounted && ticket == current) setState(() => state = data);
  }

  Future<void> open(String name) async {
    try {
      if (await channel.invokeMethod<bool>('displaySettings', name) == true) {
        return;
      }
    } on PlatformException {
      // Fall back to the manual path.
    } on MissingPluginException {
      // See above.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Öffne die App-Info von PrioCar in den Android-Einstellungen.',
          ),
        ),
      );
    }
  }

  Future<void> toggle() async {
    if (busy) return;
    if (d.tripActive) {
      d.stopTrip();
      return;
    }
    setState(() => busy = true);
    final ok = await d.startTrip();
    if (!mounted) return;
    setState(() => busy = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Zum Starten braucht PrioCar deinen genauen Standort.'),
        ),
      );
    }
  }

  Widget choice(QuickDisplay mode, String title, String help, IconData icon) {
    final selected = mode == prefs.indicator;
    return ListTile(
      leading: Icon(icon),
      selected: selected,
      title: Text(title),
      subtitle: Text(help),
      trailing: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      onTap: () => prefs.set(indicator: mode),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Im Hintergrund')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) {
          final status = state;
          final supported = status?['picture'] != false;
          final live = status?['live'] != false;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              GroupPanel(
                children: [
                  ListTile(
                    title: Text(
                      d.tripActive
                          ? 'Fahrtanzeige läuft'
                          : d.demo
                          ? 'Hamburg-Beispiel'
                          : prefs.paused
                          ? 'Fahrtanzeige gestoppt'
                          : prefs.enabled
                          ? 'Automatischer Start'
                          : 'Manueller Start',
                    ),
                    subtitle: Text(
                      d.demo
                          ? 'Das Beispiel sendet keine Live-Hinweise. Wechsle zur GPS-Fahrt.'
                          : prefs.paused
                          ? 'Du kannst die Fahrtanzeige für diese Sitzung wieder starten.'
                          : prefs.enabled
                          ? 'Mit genauem GPS startet die Anzeige automatisch. Bis zum Beenden bleibt die Ortung auch beim App-Wechsel aktiv.'
                          : 'Deine Fahrtanzeige kannst du weiterhin manuell starten.',
                    ),
                  ),
                  if (!d.demo)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      child: FilledButton.tonalIcon(
                        icon: Icon(
                          d.tripActive
                              ? Icons.stop_circle_outlined
                              : Icons.play_arrow_rounded,
                        ),
                        label: Text(
                          d.tripActive
                              ? 'Fahrtanzeige beenden'
                              : 'Jetzt starten',
                        ),
                        onPressed: busy ? null : toggle,
                      ),
                    ),
                  if (status?['blocked'] == true)
                    const ListTile(
                      title: Text(
                        'Android hat die Anzeige zuletzt blockiert. Prüfe die Freigaben.',
                      ),
                    ),
                ],
              ),
              const SectionLabel('Schwebendes Fenster'),
              GroupPanel(
                children: [
                  SwitchListTile(
                    title: const Text('Bild im Bild'),
                    secondary: const Icon(Icons.picture_in_picture_alt_rounded),
                    value: prefs.picture,
                    subtitle: Text(
                      supported
                          ? 'Beim Wechsel zum Startbildschirm siehst du Ampel und Blitzer. Auf einer Route erscheinen auch Manöver und verfügbare Spuren.'
                          : 'Auf diesem Gerät nicht verfügbar.',
                    ),
                    onChanged: (v) => prefs.set(picture: v),
                  ),
                  if (supported &&
                      prefs.picture &&
                      status?['pictureAllowed'] == false)
                    ListTile(
                      title: const Text('Bild im Bild in Android erlauben'),
                      trailing: const Icon(Icons.open_in_new),
                      onTap: () => open('picture'),
                    ),
                ],
              ),
              const SectionLabel('Zusätzlich am oberen Rand'),
              GroupPanel(
                children: [
                  choice(
                    QuickDisplay.status,
                    'Statusleiste',
                    live
                        ? 'Ein Live-Hinweis ab Android 16. Android entscheidet über Platz, Kürzung und Darstellung.'
                        : 'Erfordert Android 16 oder neuer.',
                    Icons.notifications_active_outlined,
                  ),
                  if (prefs.indicator == QuickDisplay.status) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: SegmentedButton<QuickValue>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: QuickValue.camera,
                            icon: SizedBox.square(
                              dimension: 19,
                              child: CustomPaint(painter: CameraMarker(false)),
                            ),
                            label: Text('240m', semanticsLabel: 'Blitzer'),
                          ),
                          ButtonSegment(
                            value: QuickValue.signal,
                            label: Text('🔴18s', semanticsLabel: 'Ampel'),
                          ),
                        ],
                        selected: {prefs.value},
                        onSelectionChanged: (v) => prefs.set(value: v.single),
                      ),
                    ),
                    ListTile(
                      title: Text(
                        prefs.value == QuickValue.camera
                            ? 'Blitzerentfernung'
                            : 'Ampelphase und Restzeit',
                      ),
                      subtitle: const Text(
                        'Beispiele. ≈ markiert eine unsichere Prognose, – einen fehlenden Hinweis.',
                      ),
                    ),
                    if (live && status?['promotions'] == false)
                      ListTile(
                        title: const Text('Live-Benachrichtigungen erlauben'),
                        trailing: const Icon(Icons.open_in_new),
                        onTap: () => open('status'),
                      ),
                  ],
                  choice(
                    QuickDisplay.capsule,
                    'Kamera-Kapsel',
                    'Links die Ampel, rechts das rote Blitzersymbol mit Entfernung. Je nach Gerät am Kameraloch oder darunter.',
                    Icons.lens_blur_outlined,
                  ),
                  if (prefs.indicator == QuickDisplay.capsule)
                    ListTile(
                      title: Text(
                        status?['overlay'] == true
                            ? 'Einblenden ist erlaubt'
                            : 'Einblenden über anderen Apps erlauben',
                      ),
                      subtitle: const Text(
                        'Wähle ggf. PrioCar in der App-Liste. Die Kapsel nimmt keine Eingaben entgegen und liest keine anderen Apps aus.',
                      ),
                      trailing: const Icon(Icons.open_in_new),
                      onTap: () => open('capsule'),
                    ),
                  choice(
                    QuickDisplay.off,
                    'Aus',
                    'Bild im Bild bleibt unabhängig davon verfügbar.',
                    Icons.notifications_off_outlined,
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(6, 16, 6, 0),
                child: Text(
                  'Du kannst das kleine Fenster verschieben oder schließen. Zum Beenden der Ortung im Hintergrund wähle „Beenden“ in der Fahrtbenachrichtigung. Hinweisfarben sind Prognosen. Beachte die Ampel vor Ort.',
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
