import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'drive.dart';
import 'roadwork_time.dart';
import 'route.dart';

String hamburgTimeLabel(DateTime instant) {
  final t = hamburgClock(instant);
  String d(int n) => n.toString().padLeft(2, '0');
  return '${d(t.day)}.${d(t.month)}.${t.year} ${d(t.hour)}:${d(t.minute)}';
}

Future<Uint8List> publicBytes(
  http.Client client,
  Uri url, {
  int limit = 2 * 1024 * 1024,
}) async {
  if (url.scheme != 'https') throw const FormatException('HTTPS');
  final request = http.Request('GET', url)..followRedirects = false;
  final response = await client
      .send(request)
      .timeout(const Duration(seconds: 18));
  if (response.statusCode != 200 || (response.contentLength ?? 0) > limit) {
    throw const FormatException('Response');
  }
  final bytes = BytesBuilder(copy: false);
  await for (final part in response.stream.timeout(
    const Duration(seconds: 12),
  )) {
    if (bytes.length + part.length > limit) throw const FormatException('Size');
    bytes.add(part);
  }
  return bytes.takeBytes();
}

typedef RouteQuery<T> = Future<T> Function(http.Client client);

/// Explicit, stationary-only lookup. Results stay on this route's preview.
/// A new route, background transition or revocation also cancels the client.
class RouteCheck<T extends Object> extends StatefulWidget {
  const RouteCheck({
    super.key,
    required this.drive,
    required this.route,
    required this.title,
    required this.disclosure,
    required this.query,
    required this.describe,
    this.maxAge = const Duration(minutes: 5),
    this.icon = Icons.info_outline,
    this.controls,
    this.subtitle,
    this.localOnly = false,
    this.onReceived,
    this.selection,
  });
  final Drive drive;
  final DriveRoute route;
  final String title, disclosure;
  final IconData icon;
  final Widget? controls;
  final String? subtitle;
  final bool localOnly;
  final void Function(T)? onReceived;
  final Object? selection;
  final Duration maxAge;
  final RouteQuery<T> query;
  final Widget Function(T, DateTime) describe;

  @override
  State<RouteCheck<T>> createState() => _RouteCheckState<T>();
}

class _RouteCheckState<T extends Object> extends State<RouteCheck<T>> {
  http.Client? _client;
  T? _result;
  DateTime? _received;
  Timer? _timer;
  bool _failed = false;
  bool get allowed =>
      widget.drive.visible &&
      widget.drive.parked &&
      (widget.localOnly ||
          widget.drive.routing.useCity && !widget.route.offline);

  void _clear() {
    _client?.close();
    _client = null;
    _result = null;
    _failed = false;
    _timer?.cancel();
  }

  void _sync() {
    if (!allowed) {
      _clear();
    } else if (_result != null) {
      final age = widget.drive.now.difference(_received!);
      if (age.isNegative || age >= widget.maxAge) _clear();
    }
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.drive.addListener(_sync);
  }

  @override
  void didUpdateWidget(RouteCheck<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.drive != oldWidget.drive) {
      oldWidget.drive.removeListener(_sync);
      widget.drive.addListener(_sync);
    }
    if (widget.drive != oldWidget.drive ||
        widget.route != oldWidget.route ||
        widget.selection != oldWidget.selection) {
      _clear();
    }
  }

  @override
  void dispose() {
    widget.drive.removeListener(_sync);
    _clear();
    super.dispose();
  }

  Future<void> run() async {
    if (!allowed || _client != null) return;
    _clear();
    final client = _client = http.Client();
    setState(() {});
    try {
      final result = await widget
          .query(client)
          .timeout(const Duration(seconds: 55));
      if (!mounted || _client != client || !allowed) return;
      _received = widget.drive.now;
      _result = result;
      widget.onReceived?.call(result);
      _timer = Timer.periodic(const Duration(seconds: 20), (_) => _sync());
    } catch (_) {
      if (_client == client) _failed = true;
    } finally {
      client.close();
      if (mounted && _client == client) setState(() => _client = null);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: Text(widget.title),
    subtitle: widget.subtitle == null ? null : Text(widget.subtitle!),
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(widget.disclosure),
      if (allowed && widget.controls != null) widget.controls!,
      if (!allowed)
        Text(
          !widget.drive.parked
              ? 'Nur im Stand verfügbar.'
              : 'Online mit „Offene Verkehrsdaten“ verfügbar.',
        ),
      if (allowed && _client != null) const LinearProgressIndicator(),
      if (allowed && _failed)
        const Text(
          'Abruf fehlgeschlagen oder Daten unvollständig. Lage unbekannt.',
        ),
      if (allowed && _result != null)
        widget.describe(_result!, widget.drive.now),
      if (allowed)
        TextButton.icon(
          icon: Icon(widget.icon),
          onPressed: _client == null ? run : null,
          label: Text(
            _result == null
                ? widget.localOnly
                      ? 'Jetzt prüfen'
                      : 'Jetzt abrufen'
                : 'Aktualisieren',
          ),
        ),
    ],
  );
}
