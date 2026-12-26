import 'package:flutter/material.dart';

import 'approach_motion.dart';
import 'drive.dart';
import 'fuel_search.dart';
import 'passenger_page.dart';
import 'passenger_trip.dart';
import 'map.dart';
import 'phone_estimate.dart';
import 'reports_page.dart';
import 'rest_search.dart';
import 'route.dart';
import 'sheets.dart';
import 'signals.dart';
import 'vehicle_notices.dart';

part 'signal_summary.dart';
part 'lane_strip.dart';

/// Give map, maneuvers and controls disjoint bounds, including attribution.
class DriveLayout extends StatelessWidget {
  const DriveLayout({
    this.wide,
    this.hasPanel = true,
    required this.navigating,
    required this.map,
    required this.header,
    required this.panel,
    super.key,
  });

  final bool? wide;
  final bool hasPanel;
  final bool navigating;
  final Widget map, header;
  final Widget Function(bool wide) panel;

  static bool sideBySide(BoxConstraints box) =>
      box.maxWidth >= 480 && box.maxWidth > box.maxHeight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final safe = MediaQuery.paddingOf(context);
      final size = safe.deflateSize(box.biggest);
      final wide = this.wide ?? sideBySide(BoxConstraints.tight(size));
      final top = navigating
          ? MediaQuery.withClampedTextScaling(
              maxScaleFactor: (size.height / 340).clamp(1.0, 2.0),
              child: header,
            )
          : header;
      // Changing a landscape destination opens or closes the side panel.
      // Keep the native map mounted as it moves between slots so the camera
      // can travel from the visible position and retain the driver's zoom.
      return Flex(
        direction: wide ? Axis.horizontal : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!wide) SafeArea(top: false, bottom: false, child: top),
          // Keep the map surface flush with the display. Only consume insets
          // already occupied by a sibling panel or the maneuver banner.
          Expanded(
            key: const ValueKey('drive-map'),
            child: MediaQuery.removePadding(
              context: context,
              removeTop: !wide && navigating,
              removeBottom: !wide && hasPanel,
              removeRight: wide,
              child: map,
            ),
          ),
          if (wide)
            SizedBox(
              width: (size.width * .42).clamp(252.0, 420.0) + safe.right,
              child: SafeArea(
                left: false,
                child: Column(
                  children: [
                    top,
                    Expanded(child: panel(true)),
                  ],
                ),
              ),
            )
          else if (hasPanel)
            ConstrainedBox(
              constraints: BoxConstraints(
                // Short screens need room for two lines of signal data above
                // the fixed route controls, especially with larger text.
                maxHeight:
                    safe.bottom +
                    size.height *
                        switch (size.height) {
                          _ when !navigating => .54,
                          < 340 => .54,
                          < 700 => .43,
                          _ => .34,
                        },
              ),
              child: SafeArea(top: false, child: panel(false)),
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
    final arrived = p?.atDestination == true;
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
        ? ''
        : finalLeg
        ? destination
        : parts.skip(1).join(' · ');
    final distance = interrupted || arrived ? null : meters(p.turnMeters);
    final exit = RegExp(
      r'^Im Kreisverkehr die (\d+\. Ausfahrt) nehmen$',
    ).firstMatch(action)?.group(1);
    final text =
        exit ??
        (action == 'Rechts abbiegen' || action == 'Links abbiegen'
            ? action.split(' ').first
            : action);
    final guide = interrupted || arrived ? null : p.guidance;
    final intermediate = guide != null && guide.meters < p!.turnMeters - .5;
    final icon = p == null
        ? Icons.gps_off_rounded
        : finalLeg
        ? Icons.flag_rounded
        : p.modifier == 'uturn' &&
              guide != null &&
              !intermediate &&
              guide.lanes.any((lane) => lane.recommended == LaneArrow.uRight)
        ? Icons.u_turn_right
        : turnIcon(p);
    final heading = Padding(
      padding: EdgeInsets.fromLTRB(
        14,
        14 + MediaQuery.paddingOf(context).top,
        16,
        guide == null ? 15 : 9,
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
    );
    return Material(
      color: interrupted ? const Color(0xff70400a) : const Color(0xff00664f),
      child: guide == null
          ? heading
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                heading,
                _LaneStrip(guide, intermediate: intermediate, compact: compact),
              ],
            ),
    );
  }
}

enum _RouteAction {
  search,
  compare,
  plan,
  passenger,
  fuel,
  rest,
  skip,
  departure,
  maps,
  settings,
  credits,
}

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
    this.onCompare,
    this.onPlan,
    this.onSkip,
    this.wide = false,
    this.demoOnMap = false,
    super.key,
  });

  final Drive drive;
  final VoidCallback onSearch, onSettings, onMaps, onGps, onRetry;
  final VoidCallback? onPlan, onSkip, onCompare;
  final bool wide, demoOnMap;

  Widget _controls(BuildContext context, double width) {
    final d = drive;
    final goal = d.destination;
    // On a narrow landscape panel, the trip estimate opens search.
    final searchIcon = goal == null || width >= 364;
    final path = d.located ? d.progress : null;
    final left = path == null || path.offRoute ? null : meters(path.meters);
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
                  child: SizedBox(
                    height: 48,
                    child: LayoutBuilder(
                      builder: (_, bounds) {
                        if (left == null) {
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: Icon(
                              Icons.flag_rounded,
                              color: context.muted,
                            ),
                          );
                        }
                        final time = eta?.label(
                          d.now,
                          compact: bounds.maxWidth < 202,
                        );
                        final splitTime = time != null && bounds.maxWidth < 155;
                        return FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            time == null
                                ? left
                                : splitTime
                                ? '$left\n$time'
                                : '$left · $time',
                            semanticsLabel: [
                              left,
                              if (time != null) 'Ankunft $time',
                              if (goal != null) d.places.displayName(goal),
                            ].join(' · '),
                            style: TextStyle(
                              height: 1.16,
                              fontSize: splitTime ? 17 : 20,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: context.primaryText,
                            ),
                          ),
                        );
                      },
                    ),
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
                _RouteAction.compare => onCompare?.call(),
                _RouteAction.plan => onPlan?.call(),
                _RouteAction.passenger => passengerPage(context, d),
                _RouteAction.fuel => addFuelStop(context, d),
                _RouteAction.rest => addRestStop(context, d),
                _RouteAction.skip => onSkip?.call(),
                _RouteAction.departure => DepartureOptions.open(context, d),
                _RouteAction.maps => onMaps(),
                _RouteAction.settings => onSettings(),
                _RouteAction.credits => showMapCredits(context),
              },
              itemBuilder: (_) => [
                if (goal != null) ...[
                  PopupMenuItem(
                    enabled: false,
                    child: Text(
                      d.route?.offline == true
                          ? 'Offline · ${d.places.displayName(goal)}'
                          : d.places.displayName(goal),
                      style: TextStyle(
                        color: context.primaryText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const PopupMenuDivider(),
                ],
                if (DepartureOptions.available(d))
                  const PopupMenuItem(
                    value: _RouteAction.departure,
                    child: Text('Angaben bei Abfahrt'),
                  ),
                if (onCompare != null)
                  const PopupMenuItem(
                    value: _RouteAction.compare,
                    child: Text('Routen vergleichen'),
                  ),
                if (onPlan != null)
                  PopupMenuItem(
                    value: _RouteAction.plan,
                    enabled: !d.working,
                    child: Text(
                      d.viaPoints.isEmpty
                          ? 'Stopp hinzufügen'
                          : 'Stopps bearbeiten',
                    ),
                  ),
                if (goal != null && !d.demo && d.projecting)
                  PopupMenuItem(
                    value: _RouteAction.passenger,
                    enabled: passengerReady(d),
                    child: const Text('Beifahrer · Stopp vorschlagen'),
                  ),
                if (goal != null && !d.demo)
                  PopupMenuItem(
                    value: _RouteAction.fuel,
                    enabled: d.canCompare && d.remainingStops.length < 9,
                    child: const Text('Tankstopp hinzufügen'),
                  ),
                if (goal != null && !d.demo)
                  PopupMenuItem(
                    value: _RouteAction.rest,
                    enabled: d.canCompare && d.remainingStops.length < 9,
                    child: const Text('Rastplatz suchen'),
                  ),
                if (onSkip != null && d.viaPoints.isNotEmpty)
                  PopupMenuItem(
                    value: _RouteAction.skip,
                    enabled: !d.working,
                    child: const Text('Nächsten Stopp überspringen'),
                  ),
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
                const PopupMenuItem(
                  value: _RouteAction.credits,
                  child: Text('Kartendaten'),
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
    final departure = DepartureOptions.available(d);
    final hasAlerts =
        departure ||
        d.toNextStop != null ||
        d.openDoors != 0 ||
        d.routing.active != null ||
        d.fuelWarning ||
        !d.located ||
        d.progress?.offRoute == true ||
        hit != null ||
        d.approach != null;
    final alerts = SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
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
            if (d.toNextStop case final distance?)
              InkWell(
                onTap: d.working ? null : onPlan,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: [
                      Icon(
                        Icons.pin_drop_outlined,
                        size: 20,
                        color: context.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${d.visitedStops + 1} · ${d.places.displayName(d.viaPoints.first)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        distance < 12 ? 'Am Stopp' : meters(distance),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            if (d.openDoors != 0) DoorNotice(d.openDoors),
            if (d.fuelWarning) RangeNotice(d),
            if (d.routing.offer case final offer?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () async {
                          final error = await d.routing.accept();
                          if (context.mounted && error != null) {
                            ScaffoldMessenger.of(
                              context,
                            ).showSnackBar(SnackBar(content: Text(error)));
                          }
                        },
                        icon: const Icon(Icons.alt_route_rounded),
                        label: Text(
                          '${(offer.saving / 60).floor()} Min. sparen · ab ${meters(d.routing.untilFork)}\n${offer.extra >= 0 ? '+' : '−'}${meters(offer.extra.abs())} · gleiche Stopps',
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: d.routing.decline,
                      tooltip: 'Auf Route bleiben',
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
            if (d.routing.active case final info?)
              Text(
                [
                  d.routing.queueLabel,
                  if ((info.delay ?? 0) > 60)
                    '+${(info.delay! / 60).round()} Min.',
                  info.source,
                  'vor ${d.now.difference(info.updated).inSeconds.clamp(0, 9999)} s',
                ].whereType<String>().join(' · '),
                style: TextStyle(
                  color: d.routing.queueLabel == null
                      ? context.muted
                      : context.gold,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (d.progress?.offRoute == true && !d.reversing)
              FilledButton.icon(
                onPressed: d.working ? null : onRetry,
                icon: const Icon(Icons.alt_route_rounded),
                label: const Text('Neu berechnen'),
              ),
            if (hit != null) CameraNotice(d),
            if (d.approach != null) SignalSummary(d),
            if (departure)
              TextButton.icon(
                icon: const Icon(Icons.insights_outlined),
                label: const Text('Fahrtrückblick · optionale Angaben'),
                onPressed: () => DepartureOptions.open(context, d),
              ),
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
          if (hasAlerts)
            Flexible(
              fit: wide ? FlexFit.tight : FlexFit.loose,
              child: wide ? Center(child: alerts) : alerts,
            )
          else if (wide)
            const Spacer(),
          if (hasAlerts || wide) const Divider(height: 1),
          LayoutBuilder(builder: (_, box) => _controls(context, box.maxWidth)),
        ],
      ),
    );
  }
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
                  'Demo',
                  semanticsLabel: 'Position simuliert',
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
    if (hit == null) return const SizedBox.shrink();
    final label = '${meters(hit.meters)} · ${hit.camera.label}';
    return Semantics(
      label: '$label · ${drive.street} · ${drive.cameraSource(hit.camera)}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 27,
              child: CustomPaint(painter: _CameraMarker(hit.camera.mobile)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.gold,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (drive.street != 'Straße unbekannt')
                    Text(
                      drive.street,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: context.muted),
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

/// Static counterpart of the native map marker in the distance row.
class _CameraMarker extends CustomPainter {
  const _CameraMarker(this.mobile);

  final bool mobile;

  static final _triangle = Path()
    ..moveTo(24, 48)
    ..lineTo(3.4, 12.32)
    ..quadraticBezierTo(1.5, 9.03, 5.3, 9.03)
    ..lineTo(42.7, 9.03)
    ..quadraticBezierTo(46.5, 9.03, 44.6, 12.32)
    ..close();
  static final _star = Path()
    ..moveTo(39.5, 2.2)
    ..cubicTo(40.4, 6.95, 41.7, 8.3, 46.1, 9.3)
    ..cubicTo(41.7, 10.3, 40.4, 11.65, 39.5, 16.4)
    ..cubicTo(38.6, 11.65, 37.3, 10.3, 32.9, 9.3)
    ..cubicTo(37.3, 8.3, 38.6, 6.95, 39.5, 2.2)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final red = Paint()
      ..color = mobile ? const Color(0xfff1372b) : const Color(0xffe52234);
    final white = Paint()..color = Colors.white;
    canvas.save();
    canvas.scale(size.shortestSide / 48);
    canvas.drawPath(_triangle, white);
    canvas.save();
    // Inset about 1.76 on all sides about the triangle’s centroid.
    canvas.translate(3.24, 2.98);
    canvas.scale(.865);
    canvas.drawPath(_triangle, red);
    canvas.restore();
    canvas.drawPath(
      _star,
      red
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 3.2,
    );
    canvas.drawPath(_star, white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CameraMarker oldDelegate) => oldDelegate.mobile != mobile;
}
