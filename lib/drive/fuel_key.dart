import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'design.dart';
import 'drive.dart';
import 'fuel_prices.dart';
import 'route.dart';

Future<void> fuelLink(BuildContext context, String url) async {
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      return;
    }
  } on Exception {
    // Only the static provider or licence URL is opened.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(url)));
  }
}

class FuelKeyPage extends StatefulWidget {
  const FuelKeyPage(this.drive, this.saved, {super.key});
  final Drive drive;
  final bool? saved;
  @override
  State<FuelKeyPage> createState() => _FuelKeyState();
}

class _FuelKeyState extends State<FuelKeyPage> {
  final _key = TextEditingController();
  bool _ready = false, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_secure());
  }

  Future<void> _secure() async {
    await widget.drive.protectKey(true);
    if (mounted) setState(() => _ready = true);
  }

  @override
  void dispose() {
    _key.clear();
    _key.dispose();
    unawaited(widget.drive.protectKey(false));
    super.dispose();
  }

  Future<void> _store({bool remove = false}) async {
    if (_busy || !widget.drive.parked) return;
    if (remove) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Tankerkönig-Schlüssel löschen?'),
          content: const Text('Die Suche ohne Preise bleibt verfügbar.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Löschen'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true || !widget.drive.parked) return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final result = remove
          ? FuelPrices.clear()
          : FuelPrices.save(_key.text.trim());
      _key.clear();
      final saved = await result;
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context, saved);
      }
    } on RouteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Tankerkönig')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.drive,
          builder: (_, _) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(switch (widget.saved) {
                true => 'Schlüssel auf diesem Gerät gespeichert',
                false => 'Persönlicher Schlüssel für Preise in Deutschland',
                null => 'Status des Schlüssels unbekannt',
              }, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              const Text(
                'Nur mit eigener Berechtigung verwenden. Mineralölunternehmen, Tankstellen, verbundene Unternehmen und deren IT-Dienstleister sind ausgeschlossen.',
              ),
              TextButton(
                onPressed: () => fuelLink(context, fuelProvider),
                child: const Text('Nutzungsbedingungen lesen'),
              ),
              TextButton(
                onPressed: () =>
                    fuelLink(context, 'https://onboarding.tankerkoenig.de/'),
                child: const Text('Persönlichen Schlüssel beantragen'),
              ),
              const Text(
                'Android speichert den Schlüssel verschlüsselt auf diesem Gerät. Erst „Hier suchen“ sendet ihn mit Kartenmitte und Radius an Tankerkönig. Dabei prüft der Anbieter den Zugang.',
              ),
              const SizedBox(height: 16),
              if (!widget.drive.parked)
                const Text('Schlüssel bitte im Stand einrichten.')
              else if (_ready) ...[
                TextField(
                  controller: _key,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  autofillHints: null,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'Tankerkönig-Schlüssel',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_error case final error?)
                  Text(error, style: TextStyle(color: context.gold)),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _busy ? null : _store,
                  child: Text(
                    widget.saved == true
                        ? 'Schlüssel ersetzen'
                        : 'Schlüssel speichern',
                  ),
                ),
                if (widget.saved != false)
                  TextButton(
                    onPressed: _busy ? null : () => _store(remove: true),
                    child: const Text('Schlüssel löschen'),
                  ),
              ],
              if (_busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
    ),
  );
}
