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
              for (final item
                  in snapshot.data?.customers ?? <CustomerDirectoryItem>[])
                if (item.id != null && item.id! > 0 && item.isActive != false)
                  item.id!: item,
            }.values.toList();
            return DropdownButtonFormField<int>(
              initialValue: _customer?.id,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Registered customer',
              ),
              items: [
                for (final item in customers)
                  DropdownMenuItem(
                    value: item.id,
                    child: Text(item.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _submitting
                  ? null
                  : (id) => setState(() {
                      _customer = customers.firstWhere((item) => item.id == id);
                      _firstNameController.text = _customer!.name;
                      _lastNameController.clear();
                      _phoneController.text = _customer!.phoneNumber;
                      if (_llamaya) {
                        _identityName.clear();
                        _identitySurname.clear();
                        _identityDocument.clear();
                        _identityBirth.clear();
                        _identityNationality.clear();
                        _identityEmail.text = _customer!.email;
                        _simNumberController.clear();
                      }
                    }),
              validator: (value) =>
                  value == null ? 'Select a registered customer' : null,
            );
          },
        ),
        const SizedBox(height: 12),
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
                  const SizedBox(height: 16),
                  Text(switch (_currentStep) {
                    0 => 'Selected package',
                    1 => 'Customer details',
                    _ => 'Confirm order',
                  }, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 5),
                  Text(switch (_currentStep) {
                    0 => 'Review the selected B2B package before continuing.',
                    1 => 'Assign this package to your end customer.',
                    _ => 'Confirm the customer, package and wallet charge.',
                  }, style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 18),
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
      const _SummaryRow(label: 'Quantity', value: '1'),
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
                asset, width: 94, height: 68, fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
                errorBuilder: (_, error, stack) => SizedBox(
                  width: 94, height: 68,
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
                Text(_checkoutPlanTitle(package), maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                if (package.displayProvider.trim().isNotEmpty)
                  Text(package.displayProvider, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            )),
            PackageTypeChip(packageType: package.packageType),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _CheckoutFact(icon: Icons.data_usage_rounded, value: package.dataLabel),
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
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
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
          const _SummaryRow(label: 'Quantity', value: '1'),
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
      elevation: 12,
      color: Theme.of(context).colorScheme.surface,
      shadowColor: Colors.black.withValues(alpha: .16),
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
        borderRadius: BorderRadius.circular(B2BRadius.xl),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        boxShadow: theme.brightness == Brightness.light
            ? B2BShadows.card
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                height: 30,
                width: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  step,
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
            ],
          ),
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
          Flexible(child: Text(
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

String _checkoutPlanTitle(MobilePackage package) {
  var name = package.name
      .replaceAll(RegExp(r'\[\s*esim\s*\]', caseSensitive: false), '')
      .replaceAll(RegExp(r'[_]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  final removable = [package.dataLabel, package.validityLabel];

  for (final value in removable) {
    final compact = value.replaceAll(' ', r'\s*');
    name = name.replaceAll(RegExp(compact, caseSensitive: false), '');
  }

  name = name
      .replaceAll(RegExp(r'[/|·-]+\s*$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  if (name.isNotEmpty) return name;
  if (package.destination.trim().isNotEmpty) {
    return package.destination.trim();
  }
  return 'Business data plan';
}

String _normalizeTgtIccid(String raw) {
  return raw
      .replaceAll(RegExp(r'[\s-]'), '')
      .toUpperCase()
      .replaceAll(RegExp(r'[^0-9A-Z]'), '');
}
