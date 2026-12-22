import 'package:flutter/material.dart';

import 'design.dart';
import 'drive.dart';

class GaragePage extends StatefulWidget {
  const GaragePage(this.drive, {super.key});
  final Drive drive;
  @override
  State<GaragePage> createState() => _GaragePageState();
}

class _GaragePageState extends State<GaragePage> {
  final _controls = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _controls.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Fahrzeug')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.drive,
        builder: (context, _) => LayoutBuilder(builder: _layout),
      ),
    ),
  );

  Widget _layout(BuildContext context, BoxConstraints bounds) {
    final drive = widget.drive;
    final garage = drive.garage;
    final split = bounds.maxWidth >= 600 && bounds.maxWidth > bounds.maxHeight;
    final pinned =
        !split &&
        bounds.maxHeight >= 480 &&
        bounds.maxWidth >= 320 &&
        MediaQuery.textScalerOf(context).scale(16) <= 21;
    final picker = garage.car
        ? _PaintPicker(
            drive,
            compact: bounds.maxHeight < 380,
            key: ValueKey(garage.vehicle),
          )
        : null;
    final options = _Options(drive);
    final models = _Models(drive, (vehicle) {
      if (!drive.parked) return;
      if (vehicle != garage.vehicle) garage.select(vehicle);
      // Where the picker cannot stay pinned, reveal it even for the last
      // car in the list. In landscape the model grid keeps its own position.
      if (pinned || vehicle == Vehicle.arrow) return;
      final instant = MediaQuery.disableAnimationsOf(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controls.hasClients) return;
        if (instant) {
          _controls.jumpTo(0);
        } else {
          _controls.animateTo(
            0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          );
        }
      });
    });

    final settings = SingleChildScrollView(
      controller: _controls,
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!pinned && picker != null) picker,
          options,
          if (!split) ...[const SizedBox(height: 16), models],
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!drive.parked)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Änderungen nur im Stand',
                style: TextStyle(color: context.muted),
              ),
            ),
          if (pinned && picker != null) picker,
          Expanded(
            child: !split
                ? settings
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: (bounds.maxWidth * .42).clamp(288.0, 400.0),
                        child: settings,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SingleChildScrollView(
                          primary: false,
                          padding: const EdgeInsets.only(bottom: 24),
                          child: models,
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _CarImage extends StatelessWidget {
  const _CarImage(this.vehicle, this.paint);
  final Vehicle vehicle;
  final VehiclePaint paint;

  @override
  Widget build(BuildContext context) => Image.asset(
    vehicle.thumbnail(paint),
    fit: BoxFit.contain,
    gaplessPlayback: true,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => const Icon(Icons.directions_car, size: 48),
  );
}

class _PaintPicker extends StatefulWidget {
  const _PaintPicker(this.drive, {required this.compact, super.key});
  final Drive drive;
  final bool compact;
  @override
  State<_PaintPicker> createState() => _PaintPickerState();
}

class _PaintPickerState extends State<_PaintPicker> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Decode the five alternatives only for the chosen model.
    final garage = widget.drive.garage;
    final car = garage.vehicle;
    for (final paint in car.paints) {
      if (paint != garage.paint) {
        precacheImage(
          AssetImage(car.thumbnail(paint)),
          context,
          onError: (_, _) {},
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final drive = widget.drive;
    final garage = drive.garage;
    final car = garage.vehicle;
    final paint = garage.paint;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GroupPanel(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 16, 0),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final large = MediaQuery.textScalerOf(context).scale(16) > 22;
                final stacked =
                    bounds.maxWidth < 240 || (large && !widget.compact);
                final image = SizedBox(
                  width: stacked
                      ? double.infinity
                      : (bounds.maxWidth * .43).clamp(104.0, 156.0),
                  height: stacked ? 110 : 92,
                  child: _CarImage(car, paint),
                );
                final labels = Column(
                  crossAxisAlignment: stacked
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    if (widget.compact && large)
                      Semantics(label: car.label)
                    else ...[
                      Text(
                        car.label,
                        textAlign: stacked ? TextAlign.center : TextAlign.start,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                    ],
                    Text(
                      paint.label,
                      textAlign: stacked ? TextAlign.center : TextAlign.start,
                      semanticsLabel: 'Lackierung ${paint.label}',
                      style: TextStyle(color: context.muted),
                    ),
                  ],
                );
                if (stacked) return Column(children: [image, labels]);
                return Row(
                  children: [
                    image,
                    const SizedBox(width: 12),
                    Expanded(child: labels),
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final width = bounds.maxWidth;
                final count = width >= 288
                    ? 6
                    : width >= 144
                    ? 3
                    : 2;
                final slot = (width / count).clamp(48.0, 60.0).floorToDouble();
                return Semantics(
                  container: true,
                  explicitChildNodes: true,
                  label: 'Lackierung',
                  child: Center(
                    child: SizedBox(
                      width: slot * count,
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        children: [
                          for (final choice in car.paints)
                            SizedBox(
                              width: slot,
                              height: 48,
                              child: _Swatch(
                                choice,
                                selected: choice == paint,
                                onTap: drive.parked
                                    ? () {
                                        if (drive.parked &&
                                            car == garage.vehicle &&
                                            garage.paint != choice) {
                                          garage.setPaint(choice);
                                        }
                                      }
                                    : null,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.paint, {required this.selected, required this.onTap});
  final VehiclePaint paint;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = Color(0xff000000 | paint.rgb);
    final check = color.computeLuminance() > .179 ? Colors.black : Colors.white;
    return Semantics(
      label: paint.label,
      button: true,
      selected: selected,
      enabled: onTap != null,
      inMutuallyExclusiveGroup: true,
      child: Tooltip(
        message: paint.label,
        excludeFromSemantics: true,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Center(
            child: Container(
              width: 44,
              height: 44,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  width: 2,
                  color: selected ? context.accent : Colors.transparent,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: context.primaryText.withValues(alpha: .32),
                  ),
                ),
                child: selected
                    ? Icon(Icons.check_rounded, size: 22, color: check)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Options extends StatelessWidget {
  const _Options(this.drive);
  final Drive drive;

  @override
  Widget build(BuildContext context) {
    final garage = drive.garage;
    return GroupPanel(
      children: [
        if (!garage.car)
          const ListTile(
            leading: Icon(Icons.threesixty_rounded),
            title: Text('3D-Ansicht im Stand'),
            subtitle: Text('Wähle ein Auto und seine Lackierung.'),
          )
        else
          ExpansionTile(
            leading: Icon(Icons.threesixty_rounded, color: context.accent),
            title: const Text('3D-Ansicht im Stand'),
            subtitle: Text(
              garage.onRed && drive.live
                  ? 'Bei Start, Ziel und Rot'
                  : 'Bei Start und Ziel',
            ),
            shape: const Border(),
            collapsedShape: const Border(),
            children: [
              SwitchListTile(
                title: const Text('Bei Rot einblenden'),
                subtitle: Text(
                  drive.live
                      ? 'Bei einem Halt vor einer Live-Ampel'
                      : 'Erfordert Live-Ampeln',
                ),
                value: garage.onRed,
                onChanged: drive.parked ? garage.setOnRed : null,
              ),
              SwitchListTile(
                title: const Text('Bis zum Anfahren zeigen'),
                subtitle: const Text('Auch wenn die Ampel schon grün ist'),
                value: garage.hold,
                onChanged: drive.parked && garage.onRed ? garage.setHold : null,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Text(
                  'Im Stand mit GPS öffnet der Rundpfeil auf der Handykarte die Nahansicht für 10 Sekunden. Tippe auf die Karte, um sie zu beenden. Achte immer auf die echte Ampel.',
                  style: TextStyle(color: context.muted),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _Models extends StatelessWidget {
  const _Models(this.drive, this.select);
  final Drive drive;
  final ValueChanged<Vehicle> select;

  @override
  Widget build(BuildContext context) {
    final garage = drive.garage;
    return LayoutBuilder(
      builder: (context, bounds) {
        const gap = 10.0;
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final count = ((bounds.maxWidth + gap) / (136 * scale.clamp(1.0, 1.65)))
            .floor()
            .clamp(1, 5);
        final width = (bounds.maxWidth - gap * (count - 1)) / count;
        final vehicles = Vehicle.values;
        return Column(
          children: [
            for (var start = 0; start < vehicles.length; start += count)
              Padding(
                padding: const EdgeInsets.only(bottom: gap),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: gap,
                    children: [
                      for (final vehicle in vehicles.skip(start).take(count))
                        SizedBox(
                          width: width,
                          child: _Choice(
                            vehicle,
                            paint: vehicle == Vehicle.arrow
                                ? null
                                : garage.paintFor(vehicle),
                            selected: garage.vehicle == vehicle,
                            onTap: drive.parked ? () => select(vehicle) : null,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice(
    this.vehicle, {
    required this.paint,
    required this.selected,
    required this.onTap,
  });
  final Vehicle vehicle;
  final VehiclePaint? paint;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    enabled: onTap != null,
    button: true,
    child: Material(
      color: selected
          ? Theme.of(context).colorScheme.primaryContainer
          : context.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: selected
            ? BorderSide(color: context.accent, width: 2)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 14),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 98,
                    child: vehicle == Vehicle.arrow
                        ? Icon(
                            Icons.navigation_rounded,
                            size: 50,
                            color: context.accent,
                          )
                        : _CarImage(vehicle, paint!),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    vehicle.label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (vehicle.detail case final detail?)
                    Text(
                      detail,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.muted, fontSize: 13),
                    ),
                ],
              ),
            ),
            if (selected)
              Positioned(
                top: 8,
                right: 8,
                child: Icon(
                  Icons.check_circle,
                  color: context.accent,
                  size: 20,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
