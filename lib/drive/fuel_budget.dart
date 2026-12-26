import 'package:flutter/material.dart';

import 'drive.dart';
import 'fuel_prices.dart';

String euro(double amount) =>
    '${amount.toStringAsFixed(2).replaceFirst('.', ',')} €';

/// Values are only used for this comparison and never written to the vehicle.
class FuelBudgetDialog extends StatefulWidget {
  const FuelBudgetDialog(this.drive, this.previous, {super.key});
  final Drive drive;
  final FuelBudget? previous;
  @override
  State<FuelBudgetDialog> createState() => _FuelBudgetState();
}

class _FuelBudgetState extends State<FuelBudgetDialog> {
  final _form = GlobalKey<FormState>();
  late final _routing = widget.drive.routing;
  late final values = <double?>[
    widget.previous?.litres,
    widget.previous?.consumption ??
        (_routing.electric ? null : _routing.consumption),
    widget.previous?.replacement ?? (_routing.electric ? null : _routing.price),
    widget.previous?.hourly ?? 0,
  ];

  Widget _field(int index, String label) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextFormField(
      initialValue: values[index]?.toString().replaceFirst('.', ','),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label),
      validator: (s) {
        final n = double.tryParse((s ?? '').replaceFirst(',', '.'));
        if (n == null ||
            !n.isFinite ||
            n > 10000 ||
            n < 0 ||
            n == 0 && index != 3) {
          return 'Wert prüfen';
        }
        values[index] = n;
        return null;
      },
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Tankkosten vergleichen'),
    content: Form(
      key: _form,
      child: Column(
        children: [
          const Text(
            'Schätzung für geprüfte Umwege. Vorgaben aus den Routenoptionen prüfen. Mit 0 €/h zählt nur Kraftstoff.',
          ),
          _field(0, 'Tankmenge in l'),
          _field(1, 'Verbrauch in l/100 km'),
          _field(2, 'Vergleichspreis in €/l'),
          _field(3, 'Zeitwert in €/h'),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(
              context,
              FuelBudget(
                litres: values[0]!,
                consumption: values[1]!,
                replacement: values[2]!,
                hourly: values[3]!,
              ),
            );
          }
        },
        child: const Text('Vergleichen'),
      ),
    ],
  );
}
