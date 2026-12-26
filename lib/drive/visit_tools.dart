import 'package:flutter/material.dart';

import 'city_visit.dart';
import 'charge_page.dart';
import 'parking_page.dart';

class VisitTools extends StatelessWidget {
  const VisitTools(this.session, this.onChange, {super.key});
  final CityVisit session;
  final ValueChanged<VisitChange> onChange;
  @override
  Widget build(BuildContext context) {
    Future<void> open(Widget child, {bool parking = false}) async {
      final choice = await Navigator.push<VisitChange>(
        context,
        MaterialPageRoute(builder: (_) => child),
      );
      if (context.mounted &&
          ModalRoute.isCurrentOf(context) == true &&
          (parking ? session.canPark : session.available) &&
          choice != null) {
        onChange(choice);
      }
    }

    final local = session.plan.route.offline || session.drive.offlineMode;
    final style = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      minimumSize: const Size(0, 38),
      iconSize: 18,
    );
    return Wrap(
      spacing: 8,
      children: [
        OutlinedButton.icon(
          style: style,
          onPressed: (local ? session.canBrowse : session.available)
              ? () => open(ChargePage(session, local: local))
              : null,
          icon: const Icon(Icons.ev_station_outlined),
          label: Text(
            local ? 'Ladepunkte offline ansehen' : 'Ladepause prüfen',
          ),
        ),
        if (!local &&
            session.canReplace(session.plan.stops.length - 1) &&
            !session.plan.stops.last.chargingStop)
          OutlinedButton.icon(
            style: style,
            onPressed: session.canPark
                ? () => open(ParkingPage(session), parking: true)
                : null,
            icon: const Icon(Icons.local_parking),
            label: const Text('Parken am Ziel'),
          ),
      ],
    );
  }
}
