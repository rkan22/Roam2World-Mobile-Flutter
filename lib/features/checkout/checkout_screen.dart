import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_exception.dart';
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
import 'widgets/checkout_progress.dart';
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
  late Future<CustomerDirectory> _customersFuture;
  CustomerDirectoryItem? _customer;
  String? _paymentMethod;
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
      _masorange ||
      _llamaya ||
      const [
        'worldmove',
        'tsim',
      ].contains(widget.package.provider.toLowerCase());

  int _currentStep = 0;
  bool _accepted = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _walletFuture = _walletRepository.fetchSmartWalletStatus();
    if (_registeredCheckout)
      _customersFuture = CustomersRepository().fetchCustomers();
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
    if (_currentStep > 0) {
      setState(() {
        _currentStep -= 1;
        _error = null;
      });
      return;
    }
    context.pop();
  }

  Future<void> _continueCheckout() async {
    if (_submitting || _outcomeUncertain) return;
    FocusManager.instance.primaryFocus?.unfocus();

    if (_currentStep == 0) {
      setState(() {
        _currentStep = 1;
        _error = null;
      });
      return;
    }

    if (_currentStep == 1) {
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
      if (_tsimPhysical) {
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
      }
      setState(() {
        _currentStep = 2;
        _error = null;
      });
      return;
    }

    _submit();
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

  Widget _llamayaIdentityFields() {
    Widget field(
      TextEditingController controller,
      String label, {
      int? maxLength,
      TextInputType? keyboard,
    }) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextFormField(
        controller: controller,
        enabled: !_submitting,
        maxLength: maxLength,
        keyboardType: keyboard,
        autocorrect: false,
        decoration: InputDecoration(labelText: label),
        validator: (value) => (value ?? '').trim().isEmpty ? 'Required' : null,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const Text('Customer identity for activation'),
        field(_identityName, 'Legal first name', maxLength: 100),
        field(_identitySurname, 'Legal surname', maxLength: 100),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _identityType,
          decoration: const InputDecoration(labelText: 'Identification type'),
          items: const [
            DropdownMenuItem(value: 'passport', child: Text('Passport')),
            DropdownMenuItem(value: 'nie', child: Text('NIE')),
            DropdownMenuItem(
              value: 'personal-identity-code',
              child: Text('Personal identity code'),
            ),
            DropdownMenuItem(
              value: 'business-identity-code',
              child: Text('Business identity code'),
            ),
          ],
          onChanged: _submitting
              ? null
              : (value) => setState(() => _identityType = value ?? 'passport'),
        ),
        field(_identityDocument, 'Document number', maxLength: 64),
        field(
          _identityBirth,
          'Date of birth (YYYY-MM-DD)',
          maxLength: 10,
          keyboard: TextInputType.datetime,
        ),
        field(
          _identityNationality,
          'Nationality (ISO 2 letters)',
          maxLength: 2,
        ),
        field(_identityEmail, 'Email', keyboard: TextInputType.emailAddress),
      ],
    );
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
        _identityName.clear();
        _identitySurname.clear();
        _identityDocument.clear();
        _identityBirth.clear();
        _identityNationality.clear();
        _identityEmail.text = customer.email;
        _simNumberController.clear();
      }
    });
  }

  Future<void> _registerCustomer() async {
    final customer = await showDialog<CustomerDirectoryItem>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _RegisterCustomerDialog(),
    );
    if (!mounted || customer == null) return;
    _selectCustomer(customer);
    setState(() => _customersFuture = CustomersRepository().fetchCustomers());
  }

  Widget _registeredCustomerFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FutureBuilder<CustomerDirectory>(
          future: _customersFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return TextButton(
                onPressed: () => setState(() {
                  _customersFuture = CustomersRepository().fetchCustomers();
                }),
                child: const Text('Could not load customers. Retry'),
              );
            }
            final customers = {
              for (final item in snapshot.data?.customers ?? <CustomerDirectoryItem>[])
                if (item.id != null && item.id! > 0 && item.isActive != false) item.id!: item,
              if (_customer?.id != null) _customer!.id!: _customer!,
            }.values.toList();
            return FormField<int>(
              key: ValueKey(_customer?.id),
              initialValue: _customer?.id,
              validator: (value) => value == null ? 'Select a registered customer' : null,
              builder: (field) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: _submitting ? null : () async {
                      final selected = await showDialog<CustomerDirectoryItem>(
                        context: context,
                        builder: (_) => _CustomerPicker(customers: customers),
                      );
                      if (!mounted || selected == null) return;
                      _selectCustomer(selected);
                    },
                    icon: const Icon(Icons.search_rounded, size: 18),
                    label: Text(_customer?.name ?? 'Select customer', overflow: TextOverflow.ellipsis),
                  ),
                  if (field.hasError) Text(field.errorText!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  if (_customer != null) ...[
                    if (_customer!.email.isNotEmpty) Text(_customer!.email, style: Theme.of(context).textTheme.bodySmall),
                    if (_customer!.phoneNumber.isNotEmpty) Text(_customer!.phoneNumber, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ],
              ),
            );
          },
        ),
        Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: _submitting ? null : _registerCustomer, icon: const Icon(Icons.person_add_alt_1_rounded, size: 18), label: const Text('Register Customer'))),
        const SizedBox(height: 6),
        if (!_masorange && !_cxphysical)
          DropdownButtonFormField<String>(
            initialValue: _paymentMethod,
            decoration: const InputDecoration(
              labelText: 'Customer payment method',
            ),
            items: const [
              DropdownMenuItem(value: 'cash', child: Text('Cash')),
              DropdownMenuItem(
                value: 'bank_transfer',
                child: Text('Bank transfer'),
              ),
              DropdownMenuItem(
                value: 'credit_card',
                child: Text('Credit card'),
              ),
            ],
            onChanged: _submitting
                ? null
                : (value) => setState(() => _paymentMethod = value),
            validator: (value) =>
                value == null ? 'Select payment method' : null,
          ),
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
                  CheckoutProgress(currentStep: _currentStep),
                  const SizedBox(height: 14),
                  _PackageSummary(package: package),
                  if (_currentStep == 0) ...[
                    const SizedBox(height: 12),
                    _CartSummary(package: package),
                  ],
                  if (_currentStep == 1) ...[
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
                            if (_llamaya) _llamayaIdentityFields(),
                          ] else ...[
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _firstNameController,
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
                              onFieldSubmitted: (_) {
                                FocusManager.instance.primaryFocus?.unfocus();
                              },
                              decoration: InputDecoration(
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
                  if (_currentStep == 1 && _error != null)
                    _CheckoutError(message: _error!),
                  if (_currentStep == 2) ...[
                    const SizedBox(height: 12),
                    _SectionCard(
                      step: '2',
                      title: 'Customer',
                      subtitle: 'Assigned end customer',
                      child: Column(
                        children: [
                          _SummaryRow(label: 'Name', value: _customer?.name ?? '${_firstNameController.text} ${_lastNameController.text}'.trim()),
                          if (_customer?.id != null)
                            _SummaryRow(label: 'Client ID', value: '${_customer!.id}'),
                          if ((_customer?.email ?? '').isNotEmpty)
                            _SummaryRow(label: 'Email', value: _customer!.email),
                          if (_phoneController.text.trim().isNotEmpty)
                            _SummaryRow(label: 'Phone', value: _phoneController.text.trim()),
                          if (requiresSimIdentifier)
                            _SummaryRow(label: 'ICCID / SIM', value: _simNumberController.text.trim()),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(onPressed: _submitting || _outcomeUncertain ? null : _goBack, child: const Text('Edit customer')),
                          ),
                        ],
                      ),
                    ),
                    if (_tsimPhysical && _otaQuote != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Verified server quote: USD ${_otaQuote!.amount.toStringAsFixed(2)}',
                      ),
                      const Text(
                        'SIM inventory, wallet and provider allocation verified.',
                      ),
                    ],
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
                    _SectionCard(
                      step: '3',
                      title: 'Final confirmation',
                      subtitle:
                          'Provisioning starts after the backend accepts this order.',
                      child: CheckboxListTile(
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
                        subtitle: const Text(
                          'The package price will be deducted from the business wallet.',
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      _CheckoutError(message: _error!),
                    ],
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
              currentStep: _currentStep,
              accepted: _accepted,
              submitting: _submitting || _outcomeUncertain,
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

class _CartSummary extends StatelessWidget {
  const _CartSummary({required this.package});
  final MobilePackage package;

  @override
  Widget build(BuildContext context) => _SectionCard(
    step: '1',
    title: 'Order details',
    subtitle: 'Partner pricing',
    child: Column(children: [
      _SummaryRow(label: 'Partner price', value: package.formattedPrice),
      const Divider(height: 16),
      _SummaryRow(label: 'Order total', value: package.formattedPrice, emphasized: true),
    ]),
  );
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
          _SummaryRow(label: 'Partner price', value: package.formattedPrice),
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
    required this.currentStep,
    required this.accepted,
    required this.submitting,
    required this.onCloseKeyboard,
    required this.onSubmit,
  });

  final MobilePackage package;
  final bool keyboardOpen;
  final int currentStep;
  final bool accepted;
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
                    package.isPriceAvailable &&
                        !submitting &&
                        (currentStep < 2 || accepted)
                    ? onSubmit
                    : null,
                icon: submitting
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.3),
                      )
                    : Icon(
                        currentStep == 2
                            ? Icons.lock_outline_rounded
                            : Icons.arrow_forward_rounded,
                      ),
                label: Text(
                  submitting
                      ? 'Creating B2B order...'
                      : switch (currentStep) {
                          0 => 'Continue to customer',
                          1 => 'Review order',
                          _ => 'Confirm order · ${package.formattedPrice}',
                        },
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
    'worldmove': 'Orange', 'orange-world': 'Orange', 'orange-spain': 'Orange Spain',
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

class _CustomerPicker extends StatefulWidget {
  const _CustomerPicker({required this.customers});
  final List<CustomerDirectoryItem> customers;
  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final matches = widget.customers.where((c) => '${c.name} ${c.email} ${c.phoneNumber}'.toLowerCase().contains(query.toLowerCase().trim())).toList();
    return AlertDialog(
      title: const Text('Select customer'),
      content: SizedBox(width: 420, height: 340, child: Column(children: [
        TextField(onChanged: (v) => setState(() => query = v), decoration: const InputDecoration(hintText: 'Name, email or phone', prefixIcon: Icon(Icons.search))),
        const SizedBox(height: 8),
        Expanded(child: matches.isEmpty ? const Center(child: Text('No matching customers')) : ListView.builder(
          itemCount: matches.length,
          itemBuilder: (context, i) => ListTile(
            title: Text(matches[i].name),
            subtitle: Text(matches[i].email.isNotEmpty ? matches[i].email : matches[i].phoneNumber),
            onTap: () => Navigator.of(context).pop(matches[i]),
          ),
        )),
      ])),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}

class _RegisterCustomerDialog extends StatefulWidget {
  const _RegisterCustomerDialog();
  @override
  State<_RegisterCustomerDialog> createState() => _RegisterCustomerDialogState();
}

class _RegisterCustomerDialogState extends State<_RegisterCustomerDialog> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final email = TextEditingController();
  final phone = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    name.dispose(); email.dispose(); phone.dispose();
    super.dispose();
  }
  Future<void> save() async {
    if (busy || !(form.currentState?.validate() ?? false)) return;
    setState(() { busy = true; error = null; });
    try {
      final customer = await CustomersRepository().registerCustomer(fullName: name.text, email: email.text, phone: phone.text);
      if (!mounted) return;
      Navigator.of(context).pop(customer);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Registration could not be confirmed. Check the customer directory before retrying.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Register Customer'),
      content: SingleChildScrollView(child: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(controller: name, enabled: !busy, decoration: const InputDecoration(labelText: 'Full name'), validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null),
        const SizedBox(height: 10),
        TextFormField(controller: email, enabled: !busy, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email'), validator: (v) => (v ?? '').trim().contains('@') ? null : 'Enter a valid email'),
        const SizedBox(height: 10),
        TextFormField(controller: phone, enabled: !busy, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone number'), validator: (v) => (v ?? '').replaceAll(RegExp(r'[^0-9]'), '').length >= 7 ? null : 'Enter a valid phone number'),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ]))),
      actions: [
        TextButton(onPressed: busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Saving...' : 'Register Customer')),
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
