class LlamayaIdentity {
  const LlamayaIdentity({
    required this.name,
    required this.surname,
    required this.document,
    required this.birthDate,
    required this.nationality,
    required this.type,
    required this.email,
    this.iccid = '',
  });
  final String name,
      surname,
      document,
      birthDate,
      nationality,
      type,
      email,
      iccid;

  Map<String, dynamic> toPayload({required bool physical}) {
    final date = DateTime.tryParse(birthDate);
    final now = DateTime.now();
    final cutoff = DateTime(now.year - 18, now.month, now.day);
    if (name.trim().isEmpty ||
        surname.trim().isEmpty ||
        name.length > 100 ||
        surname.length > 100 ||
        document.trim().isEmpty ||
        document.length > 64 ||
        date == null ||
        !RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(birthDate) ||
        date.toIso8601String().substring(0, 10) != birthDate ||
        date.isAfter(cutoff) ||
        !RegExp(r'^[A-Z]{2}$').hasMatch(nationality) ||
        !const [
          'business-identity-code',
          'nie',
          'passport',
          'personal-identity-code',
        ].contains(type) ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email) ||
        (physical && !RegExp(r'^[0-9]{19,20}$').hasMatch(iccid))) {
      throw const FormatException('Invalid customer identity or ICCID.');
    }
    return {
      'name': name.trim(),
      'surname': surname.trim(),
      'documentNumber': document.trim(),
      'dateOfBirth': birthDate,
      'nationalityId': nationality,
      'identificationType': type,
      'email': email.trim(),
      'language': 'eng',
      if (physical) 'iccId': iccid,
    };
  }
}
