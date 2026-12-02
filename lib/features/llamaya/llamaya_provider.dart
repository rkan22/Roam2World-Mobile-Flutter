import '../esims/esim_catalog.dart';

class LlamayaProvider {
  static bool matches(MobileEsim esim) {
    final provider = esim.provider.trim().toLowerCase();

    final actual = esim.actualProvider.trim().toLowerCase();

    final name = esim.packageName.trim().toLowerCase();

    final combined = '$provider $actual $name';

    if (combined.contains('movistar')) {
      return false;
    }

    const brands = {'llamaya', 'lyca', 'lyca spain', 'lycamobile'};

    if (brands.contains(provider) || brands.contains(actual)) {
      return true;
    }

    if (actual != 'activationsim' && provider != 'activationsim') {
      return false;
    }

    return RegExp(r'\b(llamaya|lyca|lycamobile)\b').hasMatch(name);
  }
}
