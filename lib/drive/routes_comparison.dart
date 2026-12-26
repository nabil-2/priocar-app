import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng, Distance;
import 'package:url_launcher/url_launcher.dart';

import 'design.dart';
import 'drive.dart';
import 'reports.dart';

const _channel = MethodChannel('priocar/routes');
const _distance = Distance(roundResult: false);

bool _valid(LatLng p) => p.latitude.abs() <= 90 && p.longitude.abs() <= 180;

bool _ready(Drive d, TripReport? trip) {
  final route = d.route;
  final here = d.here;
  final goal = d.destination?.point;
  return trip != null &&
      identical(trip, d.reports.current) &&
      route != null &&
      identical(route, trip.route) &&
      // The one-off paid query sends only start and end. A direct ETA
      // would silently omit the planned stops and any station detour.
      d.viaPoints.isEmpty &&
      route.station == null &&
      !d.working &&
      d.readyForComparison &&
      !d.demo &&
      !trip.free &&
      !trip.detour &&
      !trip.interrupted &&
      !trip.complete &&
      trip.departure == null &&
      trip.google == null &&
      d.progress?.offRoute != true &&
      route.points.length >= 2 &&
      route.totalMeters.isFinite &&
      route.totalMeters > 0 &&
      here != null &&
      goal != null &&
      _valid(here) &&
      _valid(goal) &&
      _distance(here, route.points.first) <= 50 &&
      _distance(goal, route.points.last) <= 80;
}

/// The Android dialog owns input and storage. Dart receives only local status
/// and a duration/distance pair from a single explicitly requested comparison.
class RoutesComparison extends StatefulWidget {
  const RoutesComparison(this.drive, {super.key});
  final Drive drive;
  @override
  State<RoutesComparison> createState() => _RoutesComparisonState();
}

class _RoutesComparisonState extends State<RoutesComparison> {
  Drive get d => widget.drive;
  bool _saved = false, _busy = false;
  String? _notice;
  TripReport? _pending;

  @override
  void initState() {
    super.initState();
    d.addListener(_changed);
    d.reports.addListener(_changed);
    unawaited(_localStatus());
  }

  Future<void> _localStatus() async {
    final saved = await _call('saved');
    if (mounted && !_busy && saved is bool) setState(() => _saved = saved);
  }

  void _changed() {
    if (_pending != null && !_ready(d, _pending)) {
      _pending = null;
      unawaited(_call('cancel'));
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    d.removeListener(_changed);
    d.reports.removeListener(_changed);
    if (_pending != null) unawaited(_call('cancel'));
    super.dispose();
  }

  Future<Object?> _call(String method, [Object? data]) async {
    try {
      final result = _channel.invokeMethod<Object>(method, data);
      if (method == 'compare') {
        return await result.timeout(const Duration(seconds: 12));
      }
      return await result;
    } catch (_) {
      // No platform or HTTP exception details are shown or logged.
      return 'unavailable';
    }
  }

  Future<bool> _confirm({required bool delete}) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              delete
                  ? 'Routes-Schlüssel löschen?'
                  : 'Google Maps einmal abfragen?',
            ),
            scrollable: true,
            content: delete
                ? const Text(
                    'Der Schlüssel wird vom Gerät entfernt. Er bleibt in Google Cloud gültig.',
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Google erhält deinen genauen Standort und die Zielkoordinaten, um die Fahrzeit mit Verkehr zu schätzen.',
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Diese Anfrage kann Kosten verursachen. Die Routes API benötigt eine aktive Abrechnung.',
                        style: TextStyle(
                          color: context.gold,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Google Maps kann einen anderen Weg wählen. Die Schätzung bleibt nur für diesen Rückblick im Arbeitsspeicher. Es folgen keine automatischen Anfragen.',
                        style: TextStyle(color: context.muted),
                      ),
                      TextButton(
                        onPressed: () async {
                          try {
                            await launchUrl(
                              Uri.parse(
                                'https://developers.google.com/maps/documentation/routes/usage-and-billing',
                              ),
                              mode: LaunchMode.externalApplication,
                            );
                          } catch (_) {
                            /* Optional browser. */
                          }
                        },
                        child: const Text('Abrechnung und Kontingente'),
                      ),
                    ],
                  ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Abbrechen'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(delete ? 'Löschen' : 'Einmal abrufen'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _delete() async {
    if (_busy || !await _confirm(delete: true) || !mounted || _busy) {
      return;
    }
    setState(() => _busy = true);
    final result = await _call('delete');
    if (!mounted) return;
    if (result == 'deleted') d.routing.forgetLegacy();
    setState(() {
      _busy = false;
      if (result == 'deleted') _saved = false;
      _notice = !_saved
          ? 'Routes-Schlüssel gelöscht.'
          : 'Löschen fehlgeschlagen.';
    });
  }

  Future<void> _select() async {
    final trip = d.reports.current;
    if (_busy || trip == null || !_ready(d, trip)) return;
    final compare = _saved;
    setState(() {
      _notice = null;
      _busy = true;
      _pending = trip;
    });
    try {
      if (compare && !await _confirm(delete: false)) return;
      if (!mounted || !identical(trip, _pending) || !_ready(d, trip)) return;
      if (!compare) {
        final status = await d.routing.edit();
        if (!mounted) return;
        _saved = false;
        _notice = switch (status) {
          'saved' =>
            'Automatische Anfragen aktiviert. Unter Fahrt & Daten verwalten.',
          'cancelled' => null,
          'moving' => 'Bitte im Stand einrichten.',
          'reused' => 'Bitte einen separaten Routes-API-Schlüssel verwenden.',
          _ =>
            'Einrichtung nicht möglich. Die manuelle Eingabe bleibt verfügbar.',
        };
        return;
      }

      final origin = d.here!;
      final goal = d.destination!.point;
      final at = d.now;
      final data = await _call('compare', {
        'lat': origin.latitude,
        'lon': origin.longitude,
        'endLat': goal.latitude,
        'endLon': goal.longitude,
      });
      if (!mounted ||
          !identical(trip, _pending) ||
          !_ready(d, trip) ||
          d.destination?.point != goal ||
          _distance(origin, d.here!) > 15 ||
          d.now.isBefore(at) ||
          d.now.difference(at) > const Duration(seconds: 12)) {
        return;
      }
      if (data case {'seconds': num seconds, 'meters': num meters}) {
        final length = trip.route!.totalMeters;
        // A similar distance cannot prove that the two routes coincide.
        if (seconds.isFinite &&
            seconds >= 1 &&
            seconds <= 86400 &&
            meters.isFinite &&
            meters > 0 &&
            (length - meters).abs() <= (length * .1).clamp(30, 2000)) {
          _pending = null;
          d.reports.googleBaseline(seconds.toDouble());
          _notice = null;
        } else {
          _notice =
              'Die Strecke weicht ab oder die Fahrzeit ist unklar. Kein automatischer Vergleich.';
        }
      } else {
        if (data == 'missing') _saved = false;
        _notice = switch (data) {
          'denied' || 'missing' || 'reused' =>
            'Bitte Schlüssel, Android-Beschränkung, Routes API und Abrechnung prüfen.',
          'quota' =>
            'Google-Kontingent erschöpft. Die manuelle Eingabe bleibt verfügbar.',
          'cancelled' => null,
          _ =>
            'Abruf fehlgeschlagen. Die Fahrzeit kann manuell eingetragen werden.',
        };
      }
    } finally {
      if (mounted) {
        setState(() {
          _pending = null;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = d.reports.current;
    final ready = _ready(d, trip);
    if (d.routing.saved) {
      return const ListTile(
        title: Text('Verkehr & Routes API'),
        subtitle: Text('Automatische Anfragen unter Fahrt & Daten verwalten.'),
      );
    }
    if (!ready && !_saved && _notice == null && !_busy) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ready || _busy) ...[
          const Divider(indent: 16),
          ListTile(
            enabled: !_busy,
            onTap: _busy ? null : _select,
            leading: const Icon(Icons.traffic_outlined),
            title: Text(
              _busy
                  ? 'Bitte warten …'
                  : _saved
                  ? 'Google-Fahrzeit mit Verkehr'
                  : 'Routes API einrichten',
            ),
            subtitle: Text(
              _saved
                  ? 'Einzelabruf, eventuell kostenpflichtig'
                  : 'Für Fahrzeiten mit Verkehr über Google Maps',
            ),
          ),
        ],
        if (_notice case final text?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Semantics(
              liveRegion: true,
              child: Text(text, style: TextStyle(color: context.muted)),
            ),
          ),
        if (_saved)
          TextButton(
            onPressed: !_busy ? _delete : null,
            child: const Text('Routes-Schlüssel löschen'),
          ),
      ],
    );
  }
}
