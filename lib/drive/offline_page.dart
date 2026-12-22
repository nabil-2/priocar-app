import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'design.dart';
import 'drive.dart';
import 'route.dart';
import 'sheets.dart' show SearchPage, copyrightUrl, openLink;

part 'offline_picker.dart';

const _offline = MethodChannel('priocar/offline');
const _periods = {1: 'Täglich', 7: 'Wöchentlich', 30: 'Alle 30 Tage'};

String? _field(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  return value.trim();
}

String _date(DateTime? date) {
  if (date == null) return 'unbekannt';
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(date.day)}.${two(date.month)}.${date.year}';
}

String _bytes(int n) {
  if (n <= 0) return '0 MB';
  if (n < 100000) return '< 0,1 MB';
  final gb = n >= 1000000000;
  final amount = n / (gb ? 1000000000 : 1000000);
  final text = amount.toStringAsFixed(amount < 10 || gb ? 1 : 0);
  return '${text.replaceFirst('.', ',')} ${gb ? 'GB' : 'MB'}';
}

String _message(Object failure) {
  if (failure is PlatformException && failure.message?.isNotEmpty == true) {
    return failure.message!;
  }
  return 'Offlinekarten sind gerade nicht verfügbar.';
}

class _Area {
  _Area(Map data)
    : id = data['id'] as String,
      name = data['name'] as String,
      state = data['state'] as String,
      automatic = data['automatic'] == true,
      error = data['error'] as String?,
      size = data['size'] as int,
      updated = data['updated'] as int,
      provider = _field(data['source']) ?? 'OpenFreeMap',
      source = DateTime.tryParse(data['sourceDate'] as String? ?? ''),
      roads = DateTime.tryParse(data['roadsDate'] as String? ?? ''),
      done = data['done'] as int,
      total = data['total'] as int;

  final String id, name, state, provider;
  final bool automatic;
  final String? error;
  final int size, updated, done, total;
  final DateTime? source, roads;

  bool get available => updated > 0;
  bool get running =>
      const {'queued', 'downloading', 'waiting'}.contains(state);
  bool get ready => state == 'ready';
  bool get failed => state == 'error';

  String get label => switch (state) {
    'queued' => 'Vorgemerkt',
    'waiting' => 'Wartet auf Verbindung',
    'downloading' => available ? 'Wird aktualisiert' : 'Wird geladen',
    'paused' => 'Pausiert',
    'error' => error?.isNotEmpty == true ? error! : 'Download fehlgeschlagen',
    'ready' => 'Offline verfügbar',
    _ => 'Status unbekannt',
  };

  String get details =>
      '${_bytes(size)} · Geladen am ${_date(DateTime.fromMillisecondsSinceEpoch(updated))}';
  String get editions =>
      '$provider · ${_date(source)}\nBRouter · ${_date(roads)}';
}

class _Storage {
  _Storage(Map data)
    : areas = (data['areas'] as List).map((a) => _Area(a as Map)).toList(),
      used = data['used'] as int,
      free = data['free'] as int,
      wifiOnly = data['wifiOnly'] as bool,
      bulk = data['bulk'] != false,
      autoUpdate = data['autoUpdate'] == true,
      updateDays = data['updateDays'] as int? ?? 30,
      preferOffline = data['preferOffline'] as bool,
      wifi = data['wifi'] as bool,
      online = data['online'] as bool;

  final List<_Area> areas;
  final int used, free, updateDays;
  final bool wifiOnly, bulk, autoUpdate, preferOffline, wifi, online;
  bool get active => areas.any((a) => a.running);
}

Future<String?> _editName(BuildContext context, String initial) {
  var name = initial;
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: const Text('Karte benennen'),
        scrollable: true,
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 60,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: InputDecoration(
            labelText: 'Name',
            errorText: name.runes.length > 60 ? 'Maximal 60 Zeichen' : null,
          ),
          onChanged: (value) => update(() => name = value.trim()),
          onFieldSubmitted: (_) {
            if (name.isNotEmpty && name.runes.length <= 60) {
              Navigator.pop(context, name);
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: name.isEmpty || name.runes.length > 60
                ? null
                : () => Navigator.pop(context, name),
            child: const Text('Speichern'),
          ),
        ],
      ),
    ),
  );
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String detail,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Zurück'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ==
    true;

/// The native store owns queues and downloads. This route only observes them
/// and never starts work on a timer.
class OfflinePage extends StatefulWidget {
  const OfflinePage(this.drive, {this.destination, super.key});
  final Drive drive;
  final Place? destination;
  @override
  State<OfflinePage> createState() => _OfflineState();
}

class _OfflineState extends State<OfflinePage> with WidgetsBindingObserver {
  _Storage? _storage;
  String? _error;
  int _revision = 0;
  Timer? _timer;
  bool _busy = false, _visible = true, _choosing = false;
  late Place? _destination = widget.destination;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _timer?.cancel();
    if (_visible && !_choosing && !_busy) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    _timer?.cancel();
    final ticket = ++_revision;
    try {
      final result = await _offline
          .invokeMapMethod('status')
          .timeout(const Duration(seconds: 10));
      if (!mounted || ticket != _revision) return;
      final data = _Storage(result!);
      setState(() {
        _storage = data;
        _error = null;
      });
      if (_destination case final place?) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _visible && ModalRoute.isCurrentOf(context) == true) {
            _destination = null;
            unawaited(_pick(place));
          }
        });
      }
    } on Object catch (e) {
      if (!mounted || ticket != _revision) return;
      setState(() => _error = _message(e));
    }
    if (_visible && !_choosing && _storage?.active == true) {
      _timer = Timer(const Duration(seconds: 1), _refresh);
    }
  }

  Future<void> _pick([Place? place]) async {
    if (_choosing || _busy) return;
    _timer?.cancel();
    _revision++;
    _choosing = true;
    final added = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _AreaPicker(widget.drive, _storage!, place),
      ),
    );
    if (!mounted) return;
    _choosing = false;
    await _refresh();
    if (added == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Download vorgemerkt')));
    }
  }

  Future<void> _command(String action, Map<String, Object> args) async {
    if (!mounted || _busy || _choosing) return;
    _timer?.cancel();
    _revision++;
    setState(() => _busy = true);
    try {
      await _offline.invokeMethod<void>(action, args);
    } on Exception catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_message(e))));
      }
    }
    if (!mounted) return;
    await _refresh();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _setting(String key, bool enabled) async {
    if (key == 'wifiOnly' &&
        !enabled &&
        !await _confirm(
          context,
          'Mobile Daten zulassen?',
          'Auch vorgemerkte Downloads können sofort starten und mehrere GB verbrauchen.',
          'Zulassen',
        )) {
      return;
    }
    await _command('settings', {key: enabled});
  }

  Future<void> _action(_Area area, String action) async {
    final args = <String, Object>{'id': area.id};
    switch (action) {
      case 'rename':
        final name = await _editName(context, area.name);
        if (name == null || name == area.name) return;
        args['name'] = name;
      case 'delete':
        if (!await _confirm(
          context,
          'Offlinekarte löschen?',
          '„${area.name}“ wird vom Gerät entfernt. Gespeicherte Orte bleiben erhalten.',
          'Löschen',
        )) {
          return;
        }
      case 'cancel':
        if (!await _confirm(
          context,
          area.available ? 'Aktualisierung abbrechen?' : 'Download abbrechen?',
          area.available
              ? 'Die bisherige Version von „${area.name}“ bleibt verfügbar.'
              : '„${area.name}“ wird aus der Downloadliste entfernt.',
          'Abbrechen',
        )) {
          return;
        }
    }
    await _command(action, args);
  }

  Widget _area(_Area area, _Storage data) {
    final progress = area.total > 0
        ? (area.done / area.total).clamp(0.0, 1.0)
        : 0.0;
    final label = area.state != 'waiting'
        ? area.label
        : !data.online
        ? 'Wartet auf Internet'
        : (data.wifiOnly || area.automatic) && !data.wifi
        ? 'Wartet auf WLAN'
        : area.label;
    return Padding(
      key: ValueKey(area.id),
      padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
      child: Row(
        children: [
          Icon(
            area.available ? Icons.offline_pin_outlined : Icons.map_outlined,
            color: area.available ? context.signalGreen : context.muted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(area.name, style: Theme.of(context).textTheme.titleMedium),
                if (area.available) ...[
                  Text(area.details, style: TextStyle(color: context.muted)),
                  Text(area.editions, style: TextStyle(color: context.muted)),
                ] else
                  Text(area.provider, style: TextStyle(color: context.muted)),
                if (!area.ready) ...[
                  Text(
                    label,
                    style: TextStyle(
                      color: area.failed ? context.signalRed : context.muted,
                    ),
                  ),
                  if (area.total > 0) ...[
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: progress,
                      borderRadius: BorderRadius.circular(4),
                      semanticsLabel: 'Fortschritt ${area.name}',
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_bytes(area.done)} von ${_bytes(area.total)}',
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: context.muted),
                    ),
                  ],
                  if (area.available)
                    Text(
                      'Bisherige Karte verfügbar',
                      style: TextStyle(color: context.signalGreen),
                    ),
                ] else
                  Text(label, style: TextStyle(color: context.signalGreen)),
              ],
            ),
          ),
          if (!area.ready)
            IconButton(
              tooltip: area.running
                  ? 'Pausieren'
                  : area.failed
                  ? 'Erneut versuchen'
                  : 'Fortsetzen',
              icon: Icon(
                area.running
                    ? Icons.pause_rounded
                    : area.failed
                    ? Icons.refresh
                    : Icons.play_arrow_rounded,
              ),
              onPressed: _busy
                  ? null
                  : () => _action(area, area.running ? 'pause' : 'resume'),
            ),
          PopupMenuButton<String>(
            tooltip: 'Optionen für ${area.name}',
            enabled: !_busy,
            onSelected: (action) => _action(area, action),
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'rename', child: Text('Umbenennen')),
              if (area.ready)
                const PopupMenuItem(
                  value: 'update',
                  child: Text('Aktualisieren'),
                )
              else
                PopupMenuItem(
                  value: 'cancel',
                  child: Text(
                    area.available
                        ? 'Aktualisierung abbrechen'
                        : 'Download abbrechen',
                  ),
                ),
              if (area.available)
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    'Löschen',
                    style: TextStyle(color: context.signalRed),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _storage;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Offlinekarten'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: 'Liste aktualisieren',
          ),
        ],
      ),
      body: SafeArea(
        child: data == null && _error == null
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: () => _busy ? Future.value() : _refresh(),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    if (_error case final error?) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: TextStyle(color: context.signalRed),
                        ),
                      ),
                      TextButton(
                        onPressed: _refresh,
                        child: const Text('Erneut versuchen'),
                      ),
                    ],
                    if (data != null) ...[
                      FilledButton.icon(
                        onPressed: _busy ? null : _pick,
                        icon: const Icon(Icons.add),
                        label: const Text('Bereich auswählen'),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '${_bytes(data.used)} belegt · ${_bytes(data.free)} frei',
                          style: TextStyle(color: context.muted),
                        ),
                      ),
                      const SectionLabel('Meine Karten'),
                      GroupPanel(
                        children: [
                          if (data.areas.isEmpty)
                            const ListTile(
                              leading: Icon(Icons.map_outlined),
                              title: Text('Noch keine Offlinekarten'),
                              subtitle: Text(
                                'Wähle einen Ausschnitt für Karte, Suche und Autorouten ohne Internet.',
                              ),
                            ),
                          for (final (index, area) in data.areas.indexed) ...[
                            if (index > 0) const Divider(indent: 52),
                            _area(area, data),
                          ],
                        ],
                      ),
                      if (data.areas.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                          child: Text(
                            'OpenFreeMap zeigt den Kartenstand, BRouter das Datum der ältesten Straßendatei. Einzelne Wege können älter sein. Gemeinsam genutzte Straßendaten zählen nur einmal.',
                            style: TextStyle(color: context.muted),
                          ),
                        ),
                      const SectionLabel('Downloads'),
                      GroupPanel(
                        children: [
                          SwitchListTile(
                            value: data.wifiOnly,
                            title: const Text('Nur über WLAN'),
                            subtitle: const Text(
                              'Downloads nur in ungetakteten Netzen',
                            ),
                            onChanged: _busy
                                ? null
                                : (v) => _setting('wifiOnly', v),
                          ),
                          if (data.bulk)
                            SwitchListTile(
                              value: data.autoUpdate,
                              title: const Text('Automatisch aktualisieren'),
                              subtitle: const Text(
                                'Nur in ungetakteten Netzen. Große Gebiete können pro Aktualisierung mehrere GB benötigen.',
                              ),
                              onChanged: _busy
                                  ? null
                                  : (v) => _setting('autoUpdate', v),
                            ),
                          if (data.bulk && data.autoUpdate)
                            PopupMenuButton<int>(
                              tooltip: 'Intervall ändern',
                              enabled: !_busy,
                              initialValue: data.updateDays,
                              onSelected: (days) =>
                                  _command('settings', {'updateDays': days}),
                              itemBuilder: (_) => [
                                for (final period in _periods.entries)
                                  CheckedPopupMenuItem(
                                    value: period.key,
                                    checked: data.updateDays == period.key,
                                    child: Text(period.value),
                                  ),
                              ],
                              child: ListTile(
                                title: const Text('Intervall'),
                                subtitle: Text(
                                  _periods[data.updateDays] ?? _periods[30]!,
                                ),
                                trailing: const Icon(Icons.arrow_drop_down),
                              ),
                            ),
                        ],
                      ),
                      const SectionLabel('Suche und Navigation'),
                      GroupPanel(
                        children: [
                          SwitchListTile(
                            value: data.preferOffline,
                            title: const Text('Nur offline suchen und routen'),
                            subtitle: const Text(
                              'Gilt für die Standardnavigation, sobald eine Karte installiert ist. Suche und Routen sind dann auf gespeicherte Gebiete beschränkt.',
                            ),
                            onChanged: _busy
                                ? null
                                : (v) => _setting('preferOffline', v),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                        child: Text(
                          'Ohne Internet nutzt PrioCar verfügbare Offlinekarten automatisch. Live-Ampeln und Meldungen bleiben separate Online-Dienste. Google nutzt eigene Daten.',
                          style: TextStyle(color: context.muted),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}
