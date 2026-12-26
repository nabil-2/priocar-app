import 'package:flutter/material.dart';

import 'city_visit.dart';
import 'charge_page.dart';
import 'federal_air_page.dart';
import 'parking_page.dart';

class VisitTools extends StatelessWidget {
  const VisitTools(this.session, this.onChange, {super.key});
  final CityVisit session;
  final ValueChanged<VisitChange> onChange;
  @override
  Widget build(BuildContext context) {
    Future<void> open(Widget child) async {
      final choice = await Navigator.push<VisitChange>(
        context,
        MaterialPageRoute(builder: (_) => child),
      );
      if (context.mounted &&
          ModalRoute.isCurrentOf(context) == true &&
          session.available &&
          choice != null) {
        onChange(choice);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: session.available && !session.plan.route.offline
              ? () => open(ChargePage(session))
              : null,
          icon: const Icon(Icons.ev_station_outlined),
          label: const Text('Ladepause prüfen'),
        ),
        OutlinedButton.icon(
          onPressed: session.available && !session.plan.route.offline
              ? () => open(ParkingPage(session))
              : null,
          icon: const Icon(Icons.local_parking),
          label: const Text('Parken am Ziel'),
        ),
        OutlinedButton.icon(
          onPressed: session.available && !session.plan.route.offline
              ? () => open(FederalAirPage(session))
              : null,
          icon: const Icon(Icons.air),
          label: const Text('Luft am Zielweg'),
        ),
      ],
    );
  }
}
