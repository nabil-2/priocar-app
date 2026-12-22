import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'drive.dart';

class TripPage extends StatefulWidget {
  const TripPage(this.drive, {super.key});
  final Drive drive;
  @override
  State<TripPage> createState() => _TripPageState();
}

class _TripPageState extends State<TripPage> {
  static const _channel = MethodChannel('priocar/device');
  Drive get d => widget.drive;
  Timer? timer;
  Uint8List? bytes;
  bool green = false, loading = false, changing = false;
  Map<String, Object>? last;
  String? error;

  @override
  void initState() {
    super.initState();
    d.addListener(onChanged);
    refresh();
    timer = Timer.periodic(const Duration(milliseconds: 500), (_) => refresh());
  }

  void onChanged() {
    if (mounted) setState(() {});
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
    if (mapEquals(last, frame)) return;
    loading = true;
    try {
      final image = await _channel.invokeMethod<Uint8List>('preview', frame);
      if (!mounted || isLive != d.tripActive) return;
      setState(() {
        bytes = image;
        last = frame;
      });
    } on PlatformException {
      if (mounted) setState(() => bytes = null);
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
      if (!ok) {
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
                  child: bytes == null || changing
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
            FilledButton.icon(
              onPressed: changing || d.demo ? null : toggle,
              icon: Icon(
                active ? Icons.stop_rounded : Icons.play_arrow_rounded,
              ),
              label: Text(
                active ? 'Fahrtanzeige beenden' : 'Fahrtanzeige starten',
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
            if (d.demo)
              const Text(
                'Beende zuerst das Hamburg-Beispiel. Simulierte Fahrtwerte werden nicht übertragen.',
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 10),
            const Text(
              'Während der Fahrtanzeige bleibt GPS auch bei gesperrtem Handy aktiv. Die gewählten Datenquellen laufen weiter. Zum Beenden hier oder in der Benachrichtigung „Beenden“ wählen.',
            ),
            const SizedBox(height: 12),
            const Text(
              'Im Auto das PrioCar-Widget wählen, sofern verfügbar. Für die Medienkarte in Android Auto PrioCar → Fahrt → Live-Anzeige öffnen und Play drücken. Die stumme Karte kann die Musik ersetzen. Pause stoppt nur die Medienkarte.',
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
