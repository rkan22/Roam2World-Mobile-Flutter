class LlamayaCheckoutInput {
  const LlamayaCheckoutInput({
    required this.productId,
    required this.clientReference,
    required this.expectedAmountUsd,
    required this.name,
    required this.surname,
    required this.documentNumber,
    required this.identificationType,
    required this.dateOfBirth,
    required this.nationalityId,
    required this.email,
    this.surname2 = '',
    this.language = 'eng',
    this.iccid,
    this.physicalSim = false,
  });

  final String productId;
  final String clientReference;
  final String expectedAmountUsd;

  final String name;
  final String surname;
  final String surname2;
  final String documentNumber;
  final String identificationType;
  final DateTime dateOfBirth;
  final String nationalityId;
  final String email;
  final String language;
  final String? iccid;
  final bool physicalSim;

  Map<String, dynamic> toJson() {
    final amount = double.tryParse(expectedAmountUsd);

    if (amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        !RegExp(r'^[0-9]+(\.[0-9]{1,2})?$').hasMatch(expectedAmountUsd)) {
      throw ArgumentError('Invalid USD charge.');
    }

    if (productId.trim().isEmpty || productId.length > 80) {
      throw ArgumentError('Invalid product.');
    }

    if (!RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(clientReference)) {
      throw ArgumentError('Invalid checkout reference.');
    }

    if (name.trim().isEmpty ||
        name.trim().length > 100 ||
        surname.trim().isEmpty ||
        surname.trim().length > 100 ||
        surname2.trim().length > 100 ||
        documentNumber.trim().isEmpty ||
        documentNumber.trim().length > 64) {
      throw ArgumentError('Invalid customer identity.');
    }

    if (!const {
      'passport',
      'nie',
      'personal-identity-code',
      'business-identity-code',
    }.contains(identificationType)) {
      throw ArgumentError('Invalid document type.');
    }

    final nationality = nationalityId.trim().toUpperCase();

    if (!RegExp(r'^[A-Z]{2}$').hasMatch(nationality)) {
      throw ArgumentError('Invalid nationality.');
    }

    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim())) {
      throw ArgumentError('Invalid email.');
    }

    if (!RegExp(r'^[a-z]{3}$').hasMatch(language)) {
      throw ArgumentError('Invalid language.');
    }

    if (dateOfBirth.isAfter(DateTime.now())) {
      throw ArgumentError('Invalid date of birth.');
    }

    if (physicalSim && !RegExp(r'^[0-9]{19,20}$').hasMatch(iccid ?? '')) {
      throw ArgumentError('Select a valid physical SIM.');
    }

    return {
      'client_reference': clientReference,
      'product_id': productId,
      'total_periods': 1,
      'expected_amount_usd': expectedAmountUsd,
      'customer': {
        'name': name.trim(),
        'surname': surname.trim(),
        if (surname2.trim().isNotEmpty) 'surname2': surname2.trim(),
        'documentNumber': documentNumber.trim(),
        'identificationType': identificationType,
        'dateOfBirth': dateOfBirth.toIso8601String().substring(0, 10),
        'nationalityId': nationality,
        'email': email.trim(),
        'language': language,
        if (physicalSim) 'iccId': iccid,
      },
    };
  }
}
