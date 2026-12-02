class KpnDailyPackage {
  const KpnDailyPackage._(this.days);

  final int days;

  static const supplierSku = 'WM-EU-B-10GB';

  static const supportedDays = [7, 10, 15, 20, 30];

  static const dailyHighSpeedGb = 10;
  static const throttleSpeed = '128Kbps';

  String get id => '$supplierSku-${days}D';

  String get name => 'KPN Europe 10GB Daily - $days Days';

  String get dataLabel => '10 GB/day';

  String get validityLabel => '$days Days';

  bool get requiresPhysicalSim => true;

  static List<KpnDailyPackage> get supported =>
      supportedDays.map(KpnDailyPackage._).toList(growable: false);

  static KpnDailyPackage? fromId(String id) {
    for (final item in supported) {
      if (item.id == id) return item;
    }

    return null;
  }

  static bool isDailySku(String id) => fromId(id) != null;

  static bool validIccid(String value) =>
      RegExp(r'^[0-9]{20}$').hasMatch(value);
}
