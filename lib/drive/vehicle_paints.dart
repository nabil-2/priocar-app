part of 'drive.dart';

extension VehicleFinishes on Vehicle {
  List<VehiclePaint> get paints => VehiclePaint.catalog[name] ?? const [];

  String thumbnail(VehiclePaint paint) =>
      'assets/garage/${paint.assetName(name)}';
}
