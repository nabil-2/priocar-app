import 'package:flutter/material.dart';

import 'city_visit.dart';
import 'charge_page.dart';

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

    final local = session.plan.route.offline || session.drive.offlineMode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: (local ? session.canBrowse : session.available)
              ? () => open(ChargePage(session, local: local))
              : null,
          icon: const Icon(Icons.ev_station_outlined),
          label: Text(
            local ? 'Ladepunkte offline ansehen' : 'Ladepause prüfen',
          ),
        ),
      ],
    );
  }
}
