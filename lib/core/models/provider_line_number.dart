/// Accept only explicit provider-issued line fields from authenticated DTOs.
/// Never fall back to customer contact information.
String? providerLineNumber(Iterable<dynamic> values) {
  for (final value in values) {
    if (value is! String) continue;
    final number = value.trim();
    if (RegExp(r'^\+?[0-9]{6,15}$').hasMatch(number) &&
        RegExp(r'[1-9]').hasMatch(number)) {
      return number;
    }
  }
  return null;
}
