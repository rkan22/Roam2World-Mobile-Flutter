import 'package:material_ui/material_ui.dart';

class LlamayaIdentityForm extends StatefulWidget {
  const LlamayaIdentityForm({
    super.key,
    required this.document,
    required this.nationality,
    required this.email,
    required this.surname2,
    required this.documentType,
    required this.birthDate,
    required this.onDocumentTypeChanged,
    required this.onBirthDateChanged,
  });

  final TextEditingController document;
  final TextEditingController nationality;
  final TextEditingController email;
  final TextEditingController surname2;
  final String documentType;
  final DateTime? birthDate;
  final ValueChanged<String> onDocumentTypeChanged;
  final ValueChanged<DateTime> onBirthDateChanged;

  @override
  State<LlamayaIdentityForm> createState() => _LlamayaIdentityFormState();
}

class _LlamayaIdentityFormState extends State<LlamayaIdentityForm> {
  TextEditingController get _document => widget.document;
  TextEditingController get _nationality => widget.nationality;
  TextEditingController get _email => widget.email;
  TextEditingController get _surname2 => widget.surname2;

  String get _documentType => widget.documentType;
  DateTime? get _birthDate => widget.birthDate;

  Future<void> _selectBirthDate(FormFieldState<DateTime> field) async {
    final now = DateTime.now();

    final selected = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 30, 1, 1),
      firstDate: DateTime(1900),
      lastDate: now,
    );

    if (!mounted || selected == null) return;

    widget.onBirthDateChanged(selected);
    field.didChange(selected);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const Text(
          'Customer identity',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text('Identity information is required by the operator.'),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _documentType,
          decoration: const InputDecoration(
            labelText: 'Document type',
            prefixIcon: Icon(Icons.badge_outlined),
          ),
          items: const [
            DropdownMenuItem(value: 'passport', child: Text('Passport')),
            DropdownMenuItem(
              value: 'personal-identity-code',
              child: Text('National identity card'),
            ),
            DropdownMenuItem(value: 'nie', child: Text('NIE')),
            DropdownMenuItem(
              value: 'business-identity-code',
              child: Text('Business identity code'),
            ),
          ],
          onChanged: (value) {
            if (value != null) {
              widget.onDocumentTypeChanged(value);
            }
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _document,
          maxLength: 64,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Document number'),
          validator: (value) => (value ?? '').trim().isEmpty
              ? 'Document number is required'
              : null,
        ),
        const SizedBox(height: 12),
        FormField<DateTime>(
          initialValue: _birthDate,
          validator: (value) =>
              value == null ? 'Date of birth is required' : null,
          builder: (field) {
            return InputDecorator(
              decoration: InputDecoration(
                labelText: 'Date of birth',
                errorText: field.errorText,
                prefixIcon: const Icon(Icons.calendar_today_outlined),
              ),
              child: InkWell(
                onTap: () => _selectBirthDate(field),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    _birthDate?.toIso8601String().substring(0, 10) ??
                        'Select date of birth',
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _nationality,
          maxLength: 2,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Nationality',
            hintText: 'TR / DE / ES',
            helperText: 'Two-letter country code',
            prefixIcon: Icon(Icons.public),
          ),
          validator: (value) {
            final code = (value ?? '').trim().toUpperCase();

            return RegExp(r'^[A-Z]{2}$').hasMatch(code)
                ? null
                : 'Enter a valid country code';
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _surname2,
          maxLength: 100,
          decoration: const InputDecoration(
            labelText: 'Second surname (optional)',
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Customer email',
            prefixIcon: Icon(Icons.email_outlined),
          ),
          validator: (value) {
            return RegExp(
                  r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                ).hasMatch((value ?? '').trim())
                ? null
                : 'Enter a valid email address';
          },
        ),
      ],
    );
  }
}
