import 'package:flutter/material.dart';

import 'approach_motion.dart';
import 'camera_feed.dart';
import 'drive.dart';
import 'map.dart';
import 'phone_estimate.dart';
import 'route.dart';
import 'sheets.dart';
import 'signals.dart';

String signalStatus(Drive d) => !d.live
    ? 'Ampelanzeige ausgeschaltet'
    : d.catalogFailed
    ? 'Ampeldaten fehlen'
    : d.catalog == null
    ? 'Ampelkatalog wird geladen …'
    : !d.hasLocalSignal
    ? 'Keine Live-Ampeln in der Nähe'
    : d.heading == null
    ? 'Warte auf Fahrtrichtung'
    : 'Keine eindeutige Ampel voraus';

String cameraStatus(Drive d) => d.cameraMode == CameraMode.direct
    ? d.sourceStatus
    : d.camerasFailed
    ? 'Kamerakarte fehlt'
    : d.cameraMode == CameraMode.dash && !d.dashAvailable
    ? d.sourceStatus
    : 'Blitzer · ${d.nearby.length} im Umkreis von 1,8 km';

String phaseLabel(Drive d, Phase? phase) =>
    phase?.de ??
    (d.signalError
        ? 'Keine Live-Daten'
        : d.history == null
        ? 'Abruf …'
        : 'Daten zu alt');

/// Keep timing estimates distinct from reference speeds in both phone views.
extension PhoneEstimateDisplay on PhoneEstimate {
  String? get displayedSpeed => speedText ?? referenceText;
  bool get _rough => speedText != null && referenceText == null && uncertain;

  Color speedColor(BuildContext context) {
    if (referenceText != null) return context.muted;
    // Reserve green for the actual phase and the explicit arrival indication.
    return _rough ? context.gold : context.primaryText;
  }

  Widget detailText(
    BuildContext context,
    String status, {
    required bool inlineConfidence,
  }) {
    final repeatedStatus = ' · $status';
    final line = referenceText != null && detail.endsWith(repeatedStatus)
        ? detail.substring(0, detail.length - repeatedStatus.length)
        : detail;
    final description = Text(
      _rough && !inlineConfidence ? 'Unsicher · $line' : line,
      style: TextStyle(
        fontSize: _rough ? 14 : 15,
        fontWeight: _rough ? FontWeight.w700 : FontWeight.w600,
        color: _rough ? context.gold : null,
      ),
    );
    final prediction = arrival;
    if (prediction == null) return description;
    final (symbol, tint) = switch (prediction.status) {
      ArrivalStatus.fits => (
        Icons.check_circle_outline_rounded,
        context.signalGreen,
      ),
      ArrivalStatus.borderline => (Icons.sync_alt_rounded, context.gold),
      ArrivalStatus.stop => (
        Icons.pause_rounded,
        context.night ? const Color(0xffffa46b) : const Color(0xff9f4000),
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        description,
        Row(
          children: [
            Icon(symbol, color: tint, size: 18),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                'Zur Linie ≈ ${prediction.seconds.round()} s · ${prediction.label}',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Text caution(BuildContext context) => Text(
    _rough
        ? 'Nur theoretisch. Nie für Grün beschleunigen.'
        : 'Ampel beachten. Nie für Grün beschleunigen.',
    style: TextStyle(color: context.muted, fontSize: 12, height: 1.4),
  );
}

/// Give map, maneuvers and controls disjoint bounds, including attribution.
class DriveLayout extends StatelessWidget {
  const DriveLayout({
    this.wide,
    required this.navigating,
    required this.map,
    required this.header,
    required this.panel,
    super.key,
  });

  final bool? wide;
  final bool navigating;
  final Widget map, header;
  final Widget Function(bool wide) panel;

  static bool sideBySide(BoxConstraints box) =>
      box.maxWidth >= 480 && box.maxWidth > box.maxHeight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final wide = this.wide ?? sideBySide(box);
      final top = navigating
          ? MediaQuery.withClampedTextScaling(
              maxScaleFactor: (box.maxHeight / 340).clamp(1.0, 2.0),
              child: header,
            )
          : header;
      if (wide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: map),
            SizedBox(
              width: (box.maxWidth * .42).clamp(252.0, 420.0),
              child: Column(
                children: [
                  top,
                  Expanded(child: panel(true)),
                ],
              ),
            ),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          top,
          Expanded(child: map),
          ConstrainedBox(
            constraints: BoxConstraints(
              // Short screens need room for two lines of signal data above
              // the fixed route controls, especially with larger text.
              maxHeight:
                  box.maxHeight *
                  switch (box.maxHeight) {
                    _ when !navigating => .54,
                    < 340 => .54,
                    < 700 => .43,
                    _ => .34,
                  },
            ),
            child: panel(false),
          ),
        ],
      );
    },
  );
}

/// The street in the instruction is the road after the turn. RouteProgress.street
/// is the current road, which can still be several kilometres from the turn.
class ManeuverBanner extends StatelessWidget {
  const ManeuverBanner({
    required this.path,
    required this.destination,
    required this.location,
    super.key,
  });

  final RouteProgress? path;
  final String destination, location;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 350;
    final p = path;
    final interrupted = p == null || p.offRoute;
    final arrived = p != null && !p.offRoute && p.meters < 20;
    final parts = p?.instruction.split(' · ') ?? const <String>[];
    final action = p == null
        ? 'Route pausiert'
        : p.offRoute
        ? 'Route verlassen'
        : arrived
        ? 'Ziel erreicht'
        : parts.first;
    final finalLeg = action == 'Ziel voraus' || arrived;
    final road = p == null
        ? location
        : p.offRoute
        ? 'Neue Route erforderlich'
        : finalLeg
        ? destination
        : parts.skip(1).join(' · ');
    final distance = interrupted || arrived ? null : meters(p.turnMeters);
    final exit = RegExp(
      r'^Im Kreisverkehr die (\d+\. Ausfahrt) nehmen$',
    ).firstMatch(action)?.group(1);
    final text = exit ?? action;
    final icon = p == null
        ? Icons.gps_off_rounded
        : finalLeg
        ? Icons.flag_rounded
        : turnIcon(p);
    return Material(
      color: interrupted ? const Color(0xff70400a) : const Color(0xff00664f),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          14,
          14 + MediaQuery.paddingOf(context).top,
          16,
          15,
        ),
        child: Row(
          children: [
            Icon(icon, size: 54, color: Colors.white),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (distance != null)
                    Row(
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              distance,
                              style: const TextStyle(
                                fontSize: 32,
                                height: 1.12,
                                letterSpacing: -.8,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                        if (road.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          Flexible(
                            flex: 2,
                            child: Text(
                              text,
                              semanticsLabel: action,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                height: 1.12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xffd0fff0),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  if (distance == null || road.isEmpty)
                    Text(
                      text,
                      semanticsLabel: action,
                      maxLines: compact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 23,
                        height: 1.16,
                      ),
                    ),
                  if (road.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        road,
                        maxLines: compact ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: interrupted
                              ? FontWeight.w500
                              : FontWeight.w600,
                          fontSize: interrupted ? 16 : 21,
                          letterSpacing: -.25,
                          height: 1.16,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _RouteAction { search, maps, settings }

/// Pinned controls stay reachable when large text or a short display requires
/// scrolling the alerts. The map has its own bounds above or beside this panel.
class NavigationSummary extends StatelessWidget {
  const NavigationSummary(
    this.drive, {
    required this.onSearch,
    required this.onSettings,
    required this.onMaps,
    required this.onGps,
    required this.onRetry,
    this.wide = false,
    this.demoOnMap = false,
    super.key,
  });

  final Drive drive;
  final VoidCallback onSearch, onSettings, onMaps, onGps, onRetry;
  final bool wide, demoOnMap;

  Widget _controls(BuildContext context, double width) {
    final d = drive;
    final goal = d.destination;
    // On a narrow landscape panel, the destination itself opens search.
    final searchIcon = goal == null || width >= 364;
    final path = d.located ? d.progress : null;
    final left = path == null || path.offRoute ? 'Ziel' : meters(path.meters);
    final eta = d.eta;
    return Material(
      color: context.panel,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        child: Row(
          children: [
            IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: context.signalRed.withValues(alpha: .12),
                foregroundColor: context.signalRed,
              ),
              onPressed: d.stopRoute,
              tooltip: 'Route beenden',
              icon: const Icon(Icons.close_rounded),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Tooltip(
                message: searchIcon ? '' : 'Ziel ändern',
                child: InkWell(
                  onTap: onSearch,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LayoutBuilder(
                        builder: (_, bounds) {
                          final time = eta?.label(
                            d.now,
                            compact: bounds.maxWidth < 196,
                          );
                          final splitTime =
                              time != null && bounds.maxWidth < 146;
                          return FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              time == null
                                  ? left
                                  : splitTime
                                  ? '$left\n$time'
                                  : '$left · $time',
                              semanticsLabel: time == null
                                  ? null
                                  : '$left · Ankunft $time',
                              maxLines: splitTime ? 2 : 1,
                              style: TextStyle(
                                height: splitTime ? 1.15 : null,
                                fontSize: splitTime ? 16 : 19,
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()],
                                color: context.primaryText,
                              ),
                            ),
                          );
                        },
                      ),
                      Text(
                        goal == null
                            ? ''
                            : d.route?.offline == true
                            ? 'Offline · ${d.places.displayName(goal)}'
                            : d.places.displayName(goal),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: context.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (goal != null) DestinationBookmark(d, goal),
            if (searchIcon)
              IconButton(
                onPressed: onSearch,
                tooltip: 'Ziel ändern',
                icon: const Icon(Icons.search_rounded),
              ),
            PopupMenuButton<_RouteAction>(
              tooltip: 'Routenoptionen',
              onSelected: (action) => switch (action) {
                _RouteAction.search => onSearch(),
                _RouteAction.maps => onMaps(),
                _RouteAction.settings => onSettings(),
              },
              itemBuilder: (_) => [
                if (!searchIcon)
                  const PopupMenuItem(
                    value: _RouteAction.search,
                    child: Text('Ziel ändern'),
                  ),
                const PopupMenuItem(
                  value: _RouteAction.maps,
                  child: Text('In Google Maps starten'),
                ),
                const PopupMenuItem(
                  value: _RouteAction.settings,
                  child: Text('Fahrt & Daten'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = drive;
    final hit = d.warnings ? d.warning : null;
    final alerts = SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!d.located) ...[
            FilledButton.icon(
              onPressed: onGps,
              icon: const Icon(Icons.gps_fixed),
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
          ] else ...[
            if (d.progress?.offRoute == true)
              FilledButton.icon(
                onPressed: d.working ? null : onRetry,
                icon: const Icon(Icons.alt_route_rounded),
                label: const Text('Neu berechnen'),
              ),
            if (hit != null) CameraNotice(d),
            if (d.approach != null)
              SignalSummary(
                d,
                expanded: wide && MediaQuery.sizeOf(context).height >= 390,
              )
            else
              _Alert(icon: Icons.traffic_outlined, label: signalStatus(d)),
            if (d.warnings && hit == null) CameraNotice(d),
          ],
        ],
      ),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: (MediaQuery.sizeOf(context).height / 320).clamp(1.0, 2.0),
      child: Column(
        mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (d.working) const LinearProgressIndicator(),
          if (d.demo && !demoOnMap) SimulationBar(onGps: onGps),
          Flexible(fit: wide ? FlexFit.tight : FlexFit.loose, child: alerts),
          const Divider(),
          LayoutBuilder(builder: (_, box) => _controls(context, box.maxWidth)),
        ],
      ),
    );
  }
}

class _Alert extends StatelessWidget {
  const _Alert({
    required this.icon,
    required this.label,
    this.color,
    this.detail,
  });

  final IconData icon;
  final String label;
  final Color? color;
  final String? detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Icon(
          icon,
          color: color ?? context.muted,
          size: detail == null ? 18 : 25,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color ?? context.muted,
                  fontSize: detail == null ? 14 : 17,
                  fontWeight: detail == null
                      ? FontWeight.w500
                      : FontWeight.w700,
                ),
              ),
              if (detail != null)
                Text(
                  detail!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.muted, fontSize: 14),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Leaves the status and route controls together even during a demonstration.
class DemoBadge extends StatelessWidget {
  const DemoBadge({required this.onGps, super.key});
  final VoidCallback onGps;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Position simuliert',
    child: Material(
      color: context.surface,
      elevation: 3,
      shadowColor: const Color(0x70051d37),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onGps,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.only(left: 14, right: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Demo',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: context.gold,
                  ),
                ),
                const SizedBox(height: 18, child: VerticalDivider(width: 20)),
                Text(
                  'Zum GPS',
                  style: TextStyle(
                    color: context.accent,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: context.accent,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class SimulationBar extends StatelessWidget {
  const SimulationBar({required this.onGps, super.key});
  final VoidCallback onGps;

  @override
  Widget build(BuildContext context) => Material(
    color: context.night ? const Color(0xff28251d) : const Color(0xfffff3d9),
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onGps,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Position simuliert',
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style: TextStyle(
                    color: context.gold,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Zum GPS',
                style: TextStyle(
                  color: context.primaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: context.primaryText,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class CameraNotice extends StatelessWidget {
  const CameraNotice(this.drive, {super.key});
  final Drive drive;
  @override
  Widget build(BuildContext context) {
    final hit = drive.warning;
    if (hit == null) {
      if (drive.cameraMode == CameraMode.offline &&
          !drive.camerasFailed &&
          drive.nearby.isEmpty) {
        return const SizedBox.shrink();
      }
      return _Alert(icon: Icons.radar, label: cameraStatus(drive));
    }
    return _Alert(
      icon: hit.camera.mobile ? Icons.radar : Icons.camera_alt_rounded,
      color: context.gold,
      label: '${meters(hit.meters)} · ${hit.camera.label}',
      detail: '${drive.street} · ${drive.cameraSource(hit.camera)}',
    );
  }
}

/// One hierarchy for free driving, navigation and Google guidance. A camera
/// report and the uncertainty on a prediction stay visible when collapsed.
class SignalSummary extends StatefulWidget {
  const SignalSummary(
    this.drive, {
    this.expanded = false,
    this.freeDrive = false,
    super.key,
  });
  final Drive drive;
  final bool expanded, freeDrive;

  @override
  State<SignalSummary> createState() => _SignalSummaryState();
}

class _SignalSummaryState extends State<SignalSummary> {
  bool? _expanded;

  @override
  Widget build(BuildContext context) {
    final d = widget.drive;
    final a = d.approach!;
    final history = d.current;
    final phase = history?.last.phase;
    final estimate = d.phoneEstimate;
    final speed = estimate.displayedSpeed;
    final show = _expanded ?? widget.expanded;
    final free = widget.freeDrive;
    final status = phaseLabel(d, phase);
    final caption = '${meters(a.meters)} · $status';
    final tint = phaseColor(context, phase);
    final speedText = speed == null
        ? null
        : Text(
            speed,
            maxLines: 1,
            style: TextStyle(
              color: estimate.speedColor(context),
              letterSpacing: -.55,
              fontSize: free ? 25 : 21,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          );
    return Semantics(
      button: true,
      expanded: show,
      hint: show ? 'Ampeldetails ausblenden' : 'Ampeldetails einblenden',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => setState(() => _expanded = !show),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                final stacked =
                    speed != null &&
                    box.maxWidth <
                        ((free ? 330 : 298) + (speed.length > 14 ? 30 : 0)) *
                            scale;
                final inlineConfidence = stacked && estimate._rough;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: tint,
                            shape: BoxShape.circle,
                          ),
                          child: const SizedBox.square(dimension: 11),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          flex: 5,
                          child: Text(
                            caption,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tint,
                              fontSize: free ? 18 : 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (!stacked && speedText != null) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 6,
                            child: FittedBox(
                              alignment: Alignment.centerRight,
                              fit: BoxFit.scaleDown,
                              child: speedText,
                            ),
                          ),
                        ],
                        const SizedBox(width: 4),
                        Icon(
                          show
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: context.muted,
                          size: 22,
                        ),
                      ],
                    ),
                    if (stacked && speedText != null)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            speedText,
                            if (inlineConfidence)
                              Padding(
                                padding: EdgeInsets.only(left: 12),
                                child: Text(
                                  'Unsicher',
                                  style: TextStyle(
                                    color: context.gold,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (free || show)
                      Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 4),
                        child: Text(
                          a.lane.name,
                          maxLines: show ? null : 1,
                          overflow: show ? null : TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: context.primaryText,
                          ),
                        ),
                      ),
                    estimate.detailText(
                      context,
                      status,
                      inlineConfidence: inlineConfidence,
                    ),
                    if (show && history != null)
                      Text(
                        'Letzte Meldung vor ${d.now.difference(history.last.when).inSeconds} s · Obergrenze ${d.cap} km/h',
                        style: TextStyle(color: context.muted, fontSize: 13),
                      ),
                    if (estimate.speedText != null || show)
                      estimate.caution(context),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
