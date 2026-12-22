// The website and thumbnail renderer consume the same catalogue as Flutter.
import 'dart:convert';
import 'dart:io';
import 'package:priobike/drive/paint_catalog.dart';

void main() {
  stdout.writeln(
    jsonEncode({
      for (final entry in VehiclePaint.catalog.entries)
        entry.key: [
          for (final paint in entry.value)
            {
              'id': paint.name,
              'label': paint.label,
              'rgb': paint.rgb,
              'image': paint.assetName(entry.key),
            },
        ],
    }),
  );
}
