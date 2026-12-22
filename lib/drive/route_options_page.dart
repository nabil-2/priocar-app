part of 'sheets.dart';

class RouteOptionsPage extends StatelessWidget {
  const RouteOptionsPage(this.drive, {super.key});
  final Drive drive;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Routenoptionen')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: drive,
        builder: (context, _) {
          final selected = drive.routePreferences;
          final enabled = drive.parked && !drive.working;
          void update(int bits) =>
              drive.setRoutePreferences(RoutePreferences.restore(bits));
          Widget mode(
            bool shortest,
            String title,
            String detail,
            IconData icon,
          ) {
            final active = selected.shortest == shortest;
            return ListTile(
              enabled: enabled,
              leading: Icon(
                icon,
                color: active ? context.accent : context.muted,
              ),
              title: Text(title),
              subtitle: Text(detail),
              selected: active,
              trailing: active
                  ? Icon(Icons.check_rounded, color: context.accent)
                  : null,
              onTap: enabled
                  ? () => update((selected.bits & 14) | (shortest ? 1 : 0))
                  : null,
            );
          }

          Widget avoid(String title, int bit) => SwitchListTile.adaptive(
            title: Text(title),
            value: (selected.bits & bit) != 0,
            onChanged: enabled ? (_) => update(selected.bits ^ bit) : null,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (!enabled)
                const _SettingsNote('Im Stand vor dem Routenstart ändern.'),
              const SectionLabel('Bevorzugte Route'),
              GroupPanel(
                children: [
                  mode(
                    false,
                    'Schnellste Route',
                    drive.googleMap
                        ? 'Google berücksichtigt die aktuelle Verkehrslage.'
                        : 'Nach geschätzter Fahrzeit, ohne Live-Verkehr.',
                    Icons.schedule_rounded,
                  ),
                  mode(
                    true,
                    'Kürzeste Strecke',
                    'Weniger Kilometer, auch wenn die Fahrt länger dauert.',
                    Icons.straighten_rounded,
                  ),
                ],
              ),
              const SectionLabel('Vermeiden'),
              GroupPanel(
                children: [
                  avoid('Mautstraßen', 2),
                  avoid('Autobahnen', 4),
                  avoid('Fähren', 8),
                ],
              ),
              _SettingsNote(
                [
                  if (selected.shortest &&
                      selected.avoid.isNotEmpty &&
                      !drive.googleMap &&
                      !drive.offlineMode)
                    'PrioCar wählt die kürzeste der vorgeschlagenen Ausweichrouten.',
                  if (selected.avoid.isNotEmpty && !drive.offlineMode)
                    'Online können unvermeidbare Abschnitte enthalten sein.',
                  if (drive.googleMap)
                    'Google Navigation sucht je nach Auswahl eine verkehrsgünstige oder kürzere Route.'
                  else if (drive.offlineMode)
                    'BRouter berechnet die Route auf diesem Gerät.'
                  else
                    'Start und Ziel gehen an ${selected.router} bei FOSSGIS.',
                ].join(' '),
              ),
              const _SettingsNote(
                'Gilt ab der nächsten Berechnung, auch in PrioCar Navi. Die externe Google-Maps-App erhält nur die Vermeidungswünsche.',
              ),
            ],
          );
        },
      ),
    ),
  );
}
