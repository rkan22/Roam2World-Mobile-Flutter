import 'llamaya_line.dart';

class LlamayaLineMatcher {
  static LlamayaLine? find({
    required List<LlamayaLine> lines,
    required String esimId,
    required String iccid,
  }) {
    if (esimId.trim().isEmpty || iccid.trim().isEmpty) {
      return null;
    }

    final matches = lines
        .where(
          (line) =>
              line.esimId == esimId &&
              line.iccid == iccid &&
              line.canCheckUsage,
        )
        .toList();

    return matches.length == 1 ? matches.single : null;
  }
}
