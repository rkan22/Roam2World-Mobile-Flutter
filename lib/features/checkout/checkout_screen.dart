import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
import '../../core/api/api_client.dart';
import 'nationality_picker.dart';
import '../../core/theme/app_colors.dart';
import '../../design_system/tokens/b2b_tokens.dart';
import '../../shared/widgets/package_type_chip.dart';
import '../../shared/widgets/package_destination_visual.dart';
import '../orders/orders_repository.dart';
import '../customers/customers_repository.dart';
import '../packages/package_catalog.dart';
import '../packages/operator_cover_assets.dart';
import '../packages/widgets/package_coverage.dart';
import '../wallet/wallet_data.dart';
import '../wallet/wallet_repository.dart';
import 'tsim_ota_repository.dart';
import 'llamaya_identity.dart';
import 'llamaya_result_screen.dart';
import 'masorange_checkout_screen.dart';
import 'masorange_physical_screen.dart';
import 'cxtravel_physical_screen.dart';

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.package});

  final MobilePackage package;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _formKey = GlobalKey<FormState>();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _simNumberController = TextEditingController();
  final _ordersRepository = OrdersRepository();
  final _walletRepository = WalletRepository();

  late Future<WalletData> _walletFuture;
  CustomerDirectoryItem? _customer;
  String? _paymentMethod;
  String _paymentNote = '';
  DateTime? _cxActivationDate;
  bool get _cxEsim => widget.package.provider.toLowerCase() == 'cxtravel' && widget.package.packageType == 'esim';
  bool get _cxDateRequired => _cxEsim && widget.package.cxtravelActivationType != 0;
  String? _masorangeIccid, _masorangePreProof;
  bool _outcomeUncertain = false;
  TsimOtaQuote? _otaQuote;
  final _identityName = TextEditingController();
  final _identitySurname = TextEditingController();
  final _identityDocument = TextEditingController();
  final _identityBirth = TextEditingController();
  final _identityNationality = TextEditingController();
  final _identityEmail = TextEditingController();
  String _identityType = 'passport';
  bool get _llamaya =>
      widget.package.provider.toLowerCase() == 'activationsim' &&
      widget.package.operatorKey == 'llamaya';
  bool get _llamayaPhysical =>
      _llamaya && widget.package.packageType == 'simcard';
  LlamayaIdentity get _identity => LlamayaIdentity(
    name: _identityName.text,
    surname: _identitySurname.text,
    document: _identityDocument.text,
    birthDate: _identityBirth.text,
    nationality: _identityNationality.text.trim().toUpperCase(),
    type: _identityType,
    email: _identityEmail.text.trim(),
    iccid: _simNumberController.text.trim(),
  );
  bool get _tsimPhysical =>
      widget.package.provider.toLowerCase() == 'tsim' &&
      widget.package.packageType == 'simcard';
  bool get _masorange => widget.package.provider.toLowerCase() == 'tiekom';
  bool get _cxphysical =>
      widget.package.provider == 'cxtravel' &&
      widget.package.packageType == 'simcard' &&
      cxtravelPhysicalSkus.containsKey(widget.package.id);
  bool get _registeredCheckout =>
      _cxphysical ||
      _cxEsim ||
      _masorange ||
      _llamaya ||
      const [
        'worldmove',
        'tsim',
      ].contains(widget.package.provider.toLowerCase());

  bool get _fieldsReady {
    if (_registeredCheckout && (_customer?.id == null || _customer!.id! <= 0)) return false;
    if (_masorange || _cxphysical) return true;
    if (_registeredCheckout && _paymentMethod == null) return false;
    if (_cxDateRequired && _cxActivationDate == null) return false;
    if (_llamaya) {
      try {
        _identity.toPayload(physical: _llamayaPhysical);
      } on FormatException {
        return false;
      }
    }
    if (_tsimPhysical && !RegExp(r'^[0-9]{19,20}$').hasMatch(_simNumberController.text.trim())) return false;
    if (widget.package.provider.toLowerCase() == 'worldmove' &&
        widget.package.packageType == 'simcard' &&
        _simNumberController.text.replaceAll(RegExp(r'\D'), '').length != 20) return false;
    if (!_registeredCheckout) {
      return _firstNameController.text.trim().isNotEmpty &&
          _lastNameController.text.trim().isNotEmpty &&
          _phoneController.text.replaceAll(RegExp(r'\D'), '').length >= 7;
    }
    return true;
  }

  bool _accepted = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _walletFuture = _walletRepository.fetchSmartWalletStatus();
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    _simNumberController.dispose();
    for (final controller in [
      _identityName,
      _identitySurname,
      _identityDocument,
      _identityBirth,
      _identityNationality,
      _identityEmail,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _goBack() {
    if (_submitting) return;
    if (_outcomeUncertain) {
      context.go('/orders');
      return;
    }
    _otaQuote = null;
    _accepted = false;
    FocusManager.instance.primaryFocus?.unfocus();
    context.pop();
  }

  Future<void> _continueCheckout() async {
    if (_submitting || _outcomeUncertain) return;
    FocusManager.instance.primaryFocus?.unfocus();

    if (!widget.package.canPurchase) return;
    if (!_masorange && !_cxphysical && !(_tsimPhysical && _otaQuote == null) && !_accepted) return;
    {
      if (!(_formKey.currentState?.validate() ?? false)) return;
      if (_registeredCheckout &&
          (_customer == null ||
              (!_masorange && !_cxphysical && _paymentMethod == null)))
        return;
      if (_cxphysical) {
        if (!widget.package.canPurchase) return;
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CxtravelPhysicalScreen(
              package: widget.package,
              clientId: _customer!.id!,
            ),
          ),
        );
        return;
      }
      if (_masorange) {
        if (!widget.package.canPurchase) return;
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => widget.package.packageType == 'simcard'
                ? MasOrangePhysicalScreen(
                    package: widget.package,
                    clientId: _customer!.id!,
                    initialIccid: _masorangeIccid,
                    preRegistrationProof: _masorangePreProof,
                  )
                : MasOrangeCheckoutScreen(
                    package: widget.package,
                    clientId: _customer!.id!,
                  ),
          ),
        );
        return;
      }
      if (_llamaya) {
        try {
          _identity.toPayload(physical: _llamayaPhysical);
        } on FormatException {
          setState(
            () => _error =
                'Check the customer identity, adult birth date, email and ICCID.',
          );
          return;
        }
      }
      if (widget.package.worldmoveDailyDays != null &&
          !widget.package.canPurchase)
        return;
      if (_tsimPhysical && _otaQuote == null) {
        setState(() {
          _submitting = true;
          _error = null;
          _otaQuote = null;
        });
        try {
          final quote = await TsimOtaRepository().preview(
            iccid: _simNumberController.text.trim(),
            sku: widget.package.id,
            clientId: _customer!.id!,
          );
          if (!mounted) return;
          if (widget.package.currency != 'USD' ||
              (quote.amount - widget.package.price).abs() >= .005) {
            throw StateError(
              'Price changed. Refresh the catalog before purchasing.',
            );
          }
          _otaQuote = quote;
          _accepted = false;
        } catch (_) {
          if (mounted)
            setState(() {
              _error =
                  'SIM verification or financial quote failed. Check inventory, price and balances, then try again.';
            });
          return;
        } finally {
          if (mounted) setState(() => _submitting = false);
        }
        // The web flow presents the server quote before the explicit payment.
        return;
      }
    }

    await _submit();
  }

  Future<void> _submit() async {
    FocusManager.instance.primaryFocus?.unfocus();

    if (!widget.package.canPurchase) {
      setState(() {
        _error = 'This package is not available for mobile checkout.';
      });
      return;
    }

    if (_outcomeUncertain ||
        _submitting ||
        !(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    if (_tsimPhysical && _otaQuote == null) return;
    if (!_accepted) {
      setState(() {
        _error = 'Confirm the order information before continuing.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final result = await _ordersRepository.createOrder(
        package: widget.package,
        firstName: _firstNameController.text,
        lastName: _lastNameController.text,
        phone: _phoneController.text,
        simNumber: _simNumberController.text,
        clientId: _customer?.id,
        email: _customer?.email,
        customerPaymentMethod: _paymentMethod,
        customerPaymentNote: _paymentNote,
        activationDate: _cxActivationDate?.toIso8601String().substring(0, 10),
        otaQuote: _otaQuote,
        llamayaIdentity: _llamaya ? _identity : null,
      );

      if (!mounted) return;
      _walletRepository.invalidateCache();
      if (_llamaya) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => LlamayaResultScreen(result: result),
          ),
        );
      } else if (_registeredCheckout) {
        // The web endpoint does not return an authoritative final charge or
        // promise immediate QR delivery. Use persisted order history instead.
        context.go('/orders');
      } else {
        context.go('/checkout/success', extra: result);
      }
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _outcomeUncertain = _registeredCheckout;
          _error = _registeredCheckout
              ? '${error.message} Check Orders before starting another purchase.'
              : error.message;
        });
    } catch (_) {
      if (mounted) {
        setState(() {
          _outcomeUncertain = _registeredCheckout;
          _error = _registeredCheckout
              ? 'Order outcome is unconfirmed. Check Orders before retrying.'
              : 'The B2B order could not be completed. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _selectCustomer(CustomerDirectoryItem customer) {
    setState(() {
      _customer = customer;
      _firstNameController.text = customer.name;
      _lastNameController.clear();
      _phoneController.text = customer.phoneNumber;
      _accepted = false;
      _otaQuote = null;
      if (_llamaya) {
        final parts = customer.name.trim().split(RegExp(r'\s+'));
        _identityName.text = parts.first;
        _identitySurname.text = parts.skip(1).join(' ');
        _identityDocument.clear();
        _identityBirth.clear();
        _identityNationality.clear();
        _identityEmail.text = customer.email;
        _simNumberController.clear();
      }
    });
  }

  Future<void> _registerCustomer() async {
    final registration = await showDialog<_CustomerRegistration>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RegisterCustomerDialog(llamaya: _llamaya, masorangeSku: _masorange && widget.package.packageType == 'simcard' ? widget.package.id : null),
    );
    if (!mounted || registration == null) return;
    _selectCustomer(registration.customer);
    setState(() {
      _paymentMethod = registration.paymentMethod;
      _paymentNote = registration.paymentNote;
      _masorangeIccid = registration.iccid;
      _masorangePreProof = registration.preProof;
      final identity = registration.identity;
      if (identity != null) {
        _identityName.text = identity.name;
        _identitySurname.text = identity.surname;
        _identityDocument.text = identity.document;
        _identityBirth.text = identity.birthDate;
        _identityNationality.text = identity.nationality;
        _identityEmail.text = identity.email;
        _identityType = identity.type;
      }
    });
  }

  Widget _registeredCustomerFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormField<int>(
          key: ValueKey(_customer?.id),
          initialValue: _customer?.id,
          validator: (value) => value == null || value <= 0 ? 'Register a customer before continuing' : null,
          builder: (field) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_customer != null) ...[
                _SummaryRow(label: 'Name', value: _customer!.name),
                if (_customer!.email.isNotEmpty) _SummaryRow(label: 'Email', value: _customer!.email),
                if (_customer!.phoneNumber.isNotEmpty) _SummaryRow(label: 'Phone', value: _customer!.phoneNumber),
              ],
              OutlinedButton.icon(
                onPressed: _submitting || _outcomeUncertain ? null : _registerCustomer,
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: Text(_customer == null ? 'Register Customer' : 'Register another customer'),
              ),
              if (field.hasError)
                Text(field.errorText!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
        if (_customer != null && _paymentMethod != null) ...[
          const SizedBox(height: 6),
          _SummaryRow(label: 'Payment method', value: _paymentLabel(_paymentMethod!)),
        ],

      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final package = widget.package;
    final provider = package.provider.toLowerCase();
    final isPhysicalSim = package.packageType.toLowerCase() == 'simcard';
    final requiresTgtIccid = provider == 'tgt' && isPhysicalSim;
    final requiresWorldmoveSim = provider == 'worldmove' && isPhysicalSim;
    final requiresSimIdentifier =
        requiresTgtIccid ||
        requiresWorldmoveSim ||
        _tsimPhysical ||
        _llamayaPhysical;

    final media = MediaQuery.of(context);
    final keyboardInset = media.viewInsets.bottom;
    final keyboardOpen = keyboardInset > 0;
    final bottomOffset = keyboardOpen
        ? keyboardInset + 8
        : media.padding.bottom + 12;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        leading: IconButton(
          onPressed: _submitting ? null : _goBack,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text('B2B Checkout'),
      ),
      body: Stack(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: Form(
              key: _formKey,
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  keyboardInset + (keyboardOpen ? 24 : 126),
                ),
                children: [
                  _PackageSummary(package: package),
                  ...[
                    const SizedBox(height: 16),
                    _SectionCard(
                      step: '1',
                      title: 'End customer',
                      subtitle:
                          'These details will be attached to the B2B order.',
                      child: Column(
                        children: [
                          if (_registeredCheckout) ...[
                            _registeredCustomerFields(),
                            if (_llamaya && _customer != null) ...[
                              const SizedBox(height: 8),
                              _SummaryRow(label: 'Identity', value: _paymentIdentityLabel(_identityType)),
                              _SummaryRow(label: 'Nationality', value: nationalityNames[_identityNationality.text] ?? _identityNationality.text),
                            ],
                          ] else ...[
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _firstNameController,
                                    onChanged: (_) => setState(() => _accepted = false),
                                    enabled: !_submitting,
                                    textInputAction: TextInputAction.next,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    autofillHints: const [
                                      AutofillHints.givenName,
                                    ],
                                    decoration: const InputDecoration(
                                      labelText: 'First name',
                                    ),
                                    validator: _required,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextFormField(
                                    controller: _lastNameController,
                                    onChanged: (_) => setState(() => _accepted = false),
                                    enabled: !_submitting,
                                    textInputAction: TextInputAction.next,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    autofillHints: const [
                                      AutofillHints.familyName,
                                    ],
                                    decoration: const InputDecoration(
                                      labelText: 'Last name',
                                    ),
                                    validator: _required,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _phoneController,
                                    onChanged: (_) => setState(() => _accepted = false),
                              enabled: !_submitting,
                              keyboardType: TextInputType.phone,
                              textInputAction: requiresSimIdentifier
                                  ? TextInputAction.next
                                  : TextInputAction.done,
                              autofillHints: const [
                                AutofillHints.telephoneNumber,
                              ],
                              onFieldSubmitted: (_) {
                                if (!requiresSimIdentifier) {
                                  FocusManager.instance.primaryFocus?.unfocus();
                                }
                              },
                              decoration: const InputDecoration(
                                labelText: 'Customer phone',
                                hintText: '+90 5xx xxx xx xx',
                                prefixIcon: Icon(Icons.phone_outlined),
                              ),
                              validator: (value) {
                                final normalized = (value ?? '').replaceAll(
                                  RegExp(r'[^0-9+]'),
                                  '',
                                );
                                final digits = normalized.replaceAll(
                                  RegExp(r'\D'),
                                  '',
                                );
                                if (digits.isEmpty) {
                                  return 'Enter the customer phone number';
                                }
                                if (digits.length < 7) {
                                  return 'Enter a valid phone number';
                                }
                                return null;
                              },
                            ),
                          ],
                          if (_cxDateRequired && _customer != null) ...[
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.calendar_today_outlined),
                              label: Text(_cxActivationDate == null ? 'Select activation date' : _cxActivationDate!.toIso8601String().substring(0, 10)),
                              onPressed: _submitting || _outcomeUncertain ? null : () async {
                                final now = DateUtils.dateOnly(DateTime.now());
                                final date = await showDatePicker(context: context, initialDate: _cxActivationDate ?? now, firstDate: now, lastDate: now.add(const Duration(days: 365)));
                                if (mounted && date != null) setState(() { _cxActivationDate = date; _accepted = false; });
                              },
                            ),
                          ],
                          if (requiresSimIdentifier) ...[
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _simNumberController,
                              enabled: !_submitting,
                              keyboardType: requiresTgtIccid
                                  ? TextInputType.text
                                  : TextInputType.number,
                              textCapitalization: TextCapitalization.characters,
                              textInputAction: TextInputAction.done,
                              autocorrect: false,
                              enableSuggestions: false,
                              maxLength: requiresTgtIccid ? 22 : 20,
                              onChanged: (_) => setState(() { _accepted = false; _otaQuote = null; }),
                              onFieldSubmitted: (_) {
                                FocusManager.instance.primaryFocus?.unfocus();
                              },
                              decoration: InputDecoration(
                                counterText: '',
                                labelText: _llamayaPhysical
                                    ? 'SIM ICCID (19–20 digits)'
                                    : _tsimPhysical
                                    ? 'Registered SIM ICCID'
                                    : requiresTgtIccid
                                    ? 'SIM ICCID / barcode'
                                    : '20-digit SIM number',
                                helperText: requiresTgtIccid
                                    ? 'Enter or paste the complete ICCID, including its final letter.'
                                    : 'Enter the number printed on the physical SIM.',
                                prefixIcon: const Icon(Icons.sim_card_outlined),
                              ),
                              validator: (value) {
                                if (_tsimPhysical || _llamayaPhysical) {
                                  return RegExp(
                                        r'^[0-9]{19,20}$',
                                      ).hasMatch((value ?? '').trim())
                                      ? null
                                      : 'Enter a registered 19–20 digit ICCID';
                                }
                                if (requiresTgtIccid) {
                                  final normalized = _normalizeTgtIccid(
                                    value ?? '',
                                  );
                                  if (normalized.length < 19 ||
                                      normalized.length > 22) {
                                    return 'Enter a valid 19–22 character ICCID';
                                  }
                                  return null;
                                }

                                final digits = (value ?? '').replaceAll(
                                  RegExp(r'\D'),
                                  '',
                                );
                                if (digits.length != 20) {
                                  return 'Enter the 20-digit SIM number';
                                }
                                return null;
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (_tsimPhysical && _otaQuote != null) ...[
                    const SizedBox(height: 12),
                    _SectionCard(step: '', title: 'Verified SIM and price', subtitle: 'Server quote — confirm before paying.', child: Column(children: [
                      _SummaryRow(label: 'ICCID', value: _otaQuote!.iccid),
                      _SummaryRow(label: 'Wallet charge', value: 'USD ${_otaQuote!.amount.toStringAsFixed(2)}'),
                    ])),
                  ],
                  if (!_masorange && !_cxphysical && (!_tsimPhysical || _otaQuote != null)) ...[
                    const SizedBox(height: 14),
                    FutureBuilder<WalletData>(
                      future: _walletFuture,
                      builder: (context, snapshot) {
                        return _WalletSummary(
                          package: package,
                          wallet: snapshot.data,
                          loading:
                              snapshot.connectionState ==
                              ConnectionState.waiting,
                          failed: snapshot.hasError,
                          onRetry: () {
                            setState(() {
                              _walletFuture = _walletRepository
                                  .fetchSmartWalletStatus();
                            });
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        value: _accepted,
                        onChanged: _submitting
                            ? null
                            : (value) {
                                setState(() {
                                  _accepted = value ?? false;
                                  if (_accepted) _error = null;
                                });
                              },
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text(
                          'Customer and package information is correct',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: const Text('The package price will be deducted from the business wallet.'),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    _CheckoutError(message: _error!),
                  ],
                ],
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: bottomOffset,
            child: _CheckoutAction(
              package: package,
              keyboardOpen: keyboardOpen,
              dedicated: _masorange || _cxphysical || (_tsimPhysical && _otaQuote == null),
              checkingSim: _tsimPhysical && _otaQuote == null,
              accepted: _accepted,
              ready: _fieldsReady,
              submitting: _submitting,
              outcomeUncertain: _outcomeUncertain,
              onCheckOrders: () => context.go('/orders'),
              onCloseKeyboard: () {
                FocusManager.instance.primaryFocus?.unfocus();
              },
              onSubmit: _continueCheckout,
            ),
          ),
        ],
      ),
    );
  }

  static String? _required(String? value) {
    return (value?.trim().isEmpty ?? true) ? 'Required' : null;
  }
}

class _PackageSummary extends StatelessWidget {
  const _PackageSummary({required this.package});
  final MobilePackage package;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final region = package.destinationKey;
    final asset = operatorCoverAsset(package, region);
    final countries = packageCoverageCountries(package);
    final coverage = countries.isEmpty
        ? package.destination
        : '${countries.length} countries';
    return _SectionCard(
      step: '1',
      title: 'Selected package',
      subtitle: '',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                asset, width: 76, height: 54, fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
                errorBuilder: (_, error, stack) => SizedBox(
                  width: 76, height: 54,
                  child: Center(child: PackageDestinationVisual(
                    code: package.countryCode,
                    destinationKey: region, size: 38,
                  )),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(package.destination, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                if (_checkoutBrand(package).isNotEmpty)
                  Text(_checkoutBrand(package), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            )),
            PackageTypeChip(packageType: package.packageType),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 4, children: [
            _CheckoutFact(icon: Icons.data_usage_rounded, value: package.dataLabel.replaceAll(RegExp(r'GB\s*GB', caseSensitive: false), 'GB'),),
            _CheckoutFact(icon: Icons.calendar_today_outlined, value: package.validityLabel),
            _CheckoutFact(icon: Icons.public_rounded, value: coverage),
            TextButton.icon(onPressed: () => showPackageCoverage(context, package), icon: const Icon(Icons.map_outlined, size: 16), label: const Text('Coverage')),
          ]),
        ],
      ),
    );
  }
}

class _CheckoutFact extends StatelessWidget {
  const _CheckoutFact({required this.icon, required this.value});
  final IconData icon;
  final String value;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: AppColors.primary),
        const SizedBox(width: 5),
        Text(value, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: scheme.onSurface)),
      ]),
    );
  }
}

class _WalletSummary extends StatelessWidget {
  const _WalletSummary({
    required this.package,
    required this.wallet,
    required this.loading,
    required this.failed,
    required this.onRetry,
  });

  final MobilePackage package;
  final WalletData? wallet;
  final bool loading;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const _SectionCard(
        step: '2',
        title: 'Business wallet',
        subtitle: 'Checking the available dealer balance.',
        child: LinearProgressIndicator(),
      );
    }

    if (failed || wallet == null) {
      return _SectionCard(
        step: '2',
        title: 'Business wallet',
        subtitle:
            'The live balance could not be loaded. The backend will still validate the order.',
        child: OutlinedButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry balance check'),
        ),
      );
    }

    final currency = wallet!.currency;
    final available = wallet!.availableAmount;
    final comparable = package.isPriceAvailable && currency.trim().toUpperCase() == package.currency.trim().toUpperCase();
    final afterOrder = available - package.price;
    final sufficient = afterOrder >= 0;

    String money(double value) {
      return '$currency ${value.toStringAsFixed(2)}';
    }

    return _SectionCard(
      step: '2',
      title: 'Order details',
      subtitle: 'Business wallet settlement',
      child: Column(
        children: [
          _SummaryRow(label: 'Wallet balance', value: money(available)),
          _SummaryRow(
            label: 'Order total',
            value: package.formattedPrice,
          ),
          const Divider(height: 28),
          _SummaryRow(
            label: 'Remaining balance',
            value: comparable ? money(afterOrder) : 'Verified at checkout',
            emphasized: true,
            valueColor: !comparable ? null : sufficient ? AppColors.primary : AppColors.danger,
          ),
          if (!comparable) ...[
            const SizedBox(height: 8),
            const Text('Wallet and package currencies differ or price is unavailable. The backend validates settlement.'),
          ],
          if (comparable && !sufficient) ...[
            const SizedBox(height: 10),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.danger,
                  size: 20,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'The wallet balance may be insufficient. Add funds before placing this order.',
                    style: TextStyle(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CheckoutAction extends StatelessWidget {
  const _CheckoutAction({
    required this.package,
    required this.keyboardOpen,
    required this.dedicated,
    required this.checkingSim,
    required this.outcomeUncertain,
    required this.onCheckOrders,
    required this.accepted,
    required this.ready,
    required this.submitting,
    required this.onCloseKeyboard,
    required this.onSubmit,
  });

  final MobilePackage package;
  final bool keyboardOpen;
  final bool dedicated;
  final bool checkingSim;
  final bool outcomeUncertain;
  final VoidCallback onCheckOrders;
  final bool accepted;
  final bool ready;
  final bool submitting;
  final VoidCallback onCloseKeyboard;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 0,
      color: Theme.of(context).colorScheme.surface,
      shadowColor: Colors.transparent,
      borderRadius: BorderRadius.circular(B2BRadius.lg),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
            if (keyboardOpen) ...[
              IconButton(
                tooltip: 'Close keyboard',
                onPressed: onCloseKeyboard,
                icon: const Icon(Icons.keyboard_hide_rounded),
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF03A9F4), foregroundColor: Colors.white, elevation: 0, shadowColor: Colors.transparent, minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed:
                    outcomeUncertain ? onCheckOrders :
                    package.canPurchase && !submitting && ready && (dedicated || accepted)
                    ? onSubmit : null,
                icon: submitting
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.3),
                      )
                    : Icon(
                        dedicated || outcomeUncertain ? Icons.arrow_forward_rounded : Icons.lock_outline_rounded,
                      ),
                label: Text(
                  outcomeUncertain ? 'Check Orders' : submitting
                      ? 'Processing...'
                      : checkingSim ? 'Check ICCID & price' : dedicated ? 'Continue to verification' : 'Confirm Purchase · ${package.formattedPrice}',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CheckoutError extends StatelessWidget {
  const _CheckoutError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: BorderRadius.circular(B2BRadius.lg),
        border: Border.all(color: AppColors.danger.withValues(alpha: .25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, color: AppColors.danger),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.step,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String step;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        boxShadow: theme.brightness == Brightness.light
            ? B2BShadows.card
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(subtitle, style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.emphasized = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool emphasized;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: emphasized
                    ? Theme.of(context).colorScheme.onSurface
                    : Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: emphasized ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          Expanded(child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: emphasized ? 17 : 14,
              color:
                  valueColor ??
                  (emphasized ? AppColors.primary : Theme.of(context).colorScheme.onSurface),
              fontWeight: FontWeight.w900,
            ),
          )),
        ],
      ),
    );
  }
}

String _checkoutBrand(MobilePackage package) {
  final key = catalogPhotoOperatorKey(package);
  const brands = {
    'worldmove': 'Orange', 'kpn': 'KPN Europe', 'orange-world': 'Orange', 'orange-spain': 'Orange Spain',
    'pluscell': 'Pluscell', 'pluscell-lite': 'Pluscell Lite', 'tsim-turkiye': 'Türk Telekom',
    'catalog-turkcell': 'Turkcell', 'llamaya': 'Llamaya', 'masorange': 'MasOrange',
    'vodafone': 'Vodafone', 'ctexcel': 'CTExcel', 'o2': 'O2', 'lebara': 'Lebara',
    'movistar': 'Movistar',
  };
  final label = package.displayProvider.trim();
  if (brands.containsKey(key)) return brands[key]!;
  if (const ['worldmove', 'tsim', 'cxtravel', 'activationsim', 'airhub', 'tgt'].contains(label.toLowerCase())) return '';
  return label;
}

String _paymentLabel(String method) => switch (method) {
  'cash' => 'Cash', 'bank_transfer' => 'Bank transfer', 'credit_card' => 'Credit card', _ => method,
};

String _paymentIdentityLabel(String type) => switch (type) {
  'passport' => 'Passport', 'nie' => 'NIE', 'personal-identity-code' => 'Personal identity code',
  'business-identity-code' => 'Business identity code', _ => type,
};

class _CustomerRegistration {
  const _CustomerRegistration(this.customer, this.paymentMethod, this.paymentNote, this.identity, {this.iccid, this.preProof});
  final String? iccid, preProof;
  final CustomerDirectoryItem customer;
  final String paymentMethod, paymentNote;
  final LlamayaIdentity? identity;
}

class _RegisterCustomerDialog extends StatefulWidget {
  const _RegisterCustomerDialog({required this.llamaya, this.masorangeSku});
  final bool llamaya;
  final String? masorangeSku;
  @override
  State<_RegisterCustomerDialog> createState() => _RegisterCustomerDialogState();
}

class _RegisterCustomerDialogState extends State<_RegisterCustomerDialog> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final email = TextEditingController();
  final phone = TextEditingController();
  final document = TextEditingController();
  final birth = TextEditingController();
  final nationality = TextEditingController();
  final nationalityLabel = TextEditingController();
  final iccid = TextEditingController();
  final paymentNote = TextEditingController();
  String identityType = 'passport';
  String? payment;
  bool busy = false;
  bool uncertain = false;
  String? error;

  @override
  void dispose() {
    for (final controller in [name, email, phone, document, birth, nationality, nationalityLabel, iccid, paymentNote]) {
      controller.dispose();
    }
    super.dispose();
  }

  LlamayaIdentity get identity {
    final parts = name.text.trim().split(RegExp(r'\s+'));
    return LlamayaIdentity(
      name: parts.first, surname: parts.skip(1).join(' '),
      document: document.text.trim(), birthDate: birth.text,
      nationality: nationality.text.trim().toUpperCase(), type: identityType,
      email: email.text.trim().toLowerCase(),
    );
  }

  Future<void> pickBirth() async {
    final now = DateTime.now();
    final cutoff = DateTime(now.year - 18, now.month, now.day);
    final date = await showDatePicker(context: context,
      initialDate: DateTime.tryParse(birth.text) ?? DateTime(now.year - 30, 1, 1),
      firstDate: DateTime(1900), lastDate: cutoff);
    if (!mounted || date == null) return;
    birth.text = date.toIso8601String().substring(0, 10);
  }

  Future<void> save() async {
    if (busy || uncertain || !(form.currentState?.validate() ?? false)) return;
    final value = widget.llamaya ? identity : null;
    try {
      // Validate the identity before registration. Physical ICCID is collected
      // during the sale, not during customer registration, as on the web.
      value?.toPayload(physical: false);
    } on FormatException {
      setState(() => error = 'Complete the legal name, document, adult birth date, nationality and email.');
      return;
    }
    if (payment == null) return;
    setState(() { busy = true; error = null; });
    try {
      String? proof;
      final sku = widget.masorangeSku;
      if (sku != null) {
        if (!const ['ALV1', 'ALV2', 'ALV3'].contains(sku)) throw const FormatException('Unsupported physical SIM');
        final verification = await ApiClient().post<Map<String, dynamic>>(
          '/api/v1/tiekom/physical-sim/iccid-verifica/',
          data: {'iccid': iccid.text.trim(), 'supplier_code': sku, 'pre_registration': true},
          parser: (body) => Map<String, dynamic>.from(body as Map),
        );
        final candidate = verification['registration_proof'];
        if (verification['success'] != true || verification['registration_checked'] != true ||
            verification['supplier_registered'] != false || verification['can_register_customer'] != true ||
            verification['supplier_code'] != sku || verification['checkout_enabled'] != false ||
            verification['supplier_activation_sent'] != false || candidate is! String || candidate.isEmpty) {
          if (mounted) setState(() => error = 'ICCID verification failed. Customer was not registered.');
          return;
        }
        proof = candidate;
      }
      if (!mounted) return;
      final customer = await CustomersRepository().registerCustomer(
        fullName: name.text, email: email.text, phone: phone.text,
        passportNumber: document.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(_CustomerRegistration(customer, payment!, paymentNote.text.trim(), value, iccid: widget.masorangeSku == null ? null : iccid.text.trim(), preProof: proof));
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() {
        uncertain = true;
        error = 'Registration could not be confirmed. Check the customer directory before retrying.';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(TextEditingController controller, String label, {
    TextInputType? keyboard, int? maxLength, bool required = true,
    String? Function(String?)? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller, enabled: !busy && !uncertain,
      keyboardType: keyboard, maxLength: maxLength,
      decoration: InputDecoration(labelText: label, counterText: '', isDense: true),
      validator: validator ?? (required ? (v) => (v ?? '').trim().isEmpty ? 'Required' : null : null),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Register Customer'),
      content: SizedBox(width: 420, child: SingleChildScrollView(
        child: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.masorangeSku != null)
            field(iccid, 'SIM ICCID (19 digits)', keyboard: TextInputType.number, maxLength: 19,
              validator: (v) => RegExp(r'^[0-9]{19}$').hasMatch((v ?? '').trim()) ? null : 'Enter exactly 19 digits'),
          field(name, 'Full name'),
          field(email, 'Email', keyboard: TextInputType.emailAddress,
            validator: (v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email'),
          field(phone, 'Phone number (+ country code)', keyboard: TextInputType.phone,
            validator: (v) => RegExp(r'^\+[0-9]{9,14}$').hasMatch((v ?? '').replaceAll(RegExp(r'\s'), '')) ? null : 'Include country code, e.g. +905551234567'),
          if (widget.llamaya) ...[
            DropdownButtonFormField<String>(
              initialValue: identityType,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Identification type'),
              items: ['passport', 'nie', 'personal-identity-code', 'business-identity-code'].map((v) => DropdownMenuItem(value: v, child: Text(_paymentIdentityLabel(v)))).toList(),
              onChanged: busy || uncertain ? null : (v) => setState(() => identityType = v ?? 'passport'),
            ),
            const SizedBox(height: 10),
            field(document, 'Document number', maxLength: 50),
            TextFormField(controller: birth, readOnly: true, enabled: !busy && !uncertain,
              onTap: pickBirth, decoration: const InputDecoration(labelText: 'Date of birth', suffixIcon: Icon(Icons.calendar_today_outlined)),
              validator: (v) => (v ?? '').isEmpty ? 'Required' : null),
            const SizedBox(height: 10),
            TextFormField(controller: nationalityLabel, readOnly: true, enabled: !busy && !uncertain,
              decoration: const InputDecoration(labelText: 'Nationality', suffixIcon: Icon(Icons.search)),
              validator: (_) => nationalityNames.containsKey(nationality.text) ? null : 'Select nationality',
              onTap: () async {
                final selected = await showNationalityPicker(context);
                if (!mounted || selected == null) return;
                nationality.text = selected;
                nationalityLabel.text = nationalityNames[selected]!;
              }),
            const SizedBox(height: 10),
          ],
          DropdownButtonFormField<String>(
            initialValue: payment,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Customer payment method'),
            items: ['cash', 'credit_card', 'bank_transfer'].map((v) => DropdownMenuItem(value: v, child: Text(_paymentLabel(v)))).toList(),
            onChanged: busy || uncertain ? null : (v) => setState(() => payment = v),
            validator: (v) => v == null ? 'Select payment method' : null,
          ),
          const SizedBox(height: 10),
          field(paymentNote, 'Payment note (optional)', required: false, maxLength: 250),
          if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ])),
      )),
      actions: [
        TextButton(onPressed: busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: busy || uncertain ? null : save, child: Text(busy ? 'Saving...' : 'Register Customer')),
      ],
    ),
  );
}

String _normalizeTgtIccid(String raw) {
  return raw
      .replaceAll(RegExp(r'[\s-]'), '')
      .toUpperCase()
      .replaceAll(RegExp(r'[^0-9A-Z]'), '');
}
