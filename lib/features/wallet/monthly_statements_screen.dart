import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/api_client.dart';
import '../../core/storage/token_storage.dart';
import '../../design_system/components/b2b_workspace_layout.dart';

class MonthlyStatementsScreen extends StatefulWidget {
  const MonthlyStatementsScreen({super.key, this.api, this.tokenStorage});

  final ApiClient? api;
  final TokenStorage? tokenStorage;

  @override
  State<MonthlyStatementsScreen> createState() => _MonthlyStatementsScreenState();
}

class _MonthlyStatementsScreenState extends State<MonthlyStatementsScreen> {
  late final _api = widget.api ?? ApiClient();
  late final _storage = widget.tokenStorage ?? TokenStorage();
  static const _path = '/api/v1/payments/my-monthly-statements/';
  List<Map<String, dynamic>> _rows = [];
  Map<String, dynamic>? _readiness;
  DateTime _month = DateTime.now();
  bool _loading = true;
  bool _downloading = false;
  String? _error;
  String? _readinessError;
  int _request = 0;
  String get _monthKey => '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final month = _monthKey;
    setState(() {
      _loading = true;
      _error = null;
      _readinessError = null;
      _rows = [];
      _readiness = null;
    });
    try {
      final profile = await _storage.readProfile();
      if (!const ['reseller', 'dealer'].contains(profile?['role']?.toString().toLowerCase())) {
        throw StateError('Partner account required.');
      }
      final result = await _api.get<Map<String, dynamic>>(_path,
        parser: (raw) => Map<String, dynamic>.from(raw as Map));
      if (result['success'] != true || result['results'] is! List) {
        throw const FormatException('Invalid statements response.');
      }
      final rows = (result['results'] as List).map((row) =>
          Map<String, dynamic>.from(row as Map)).toList();
      if (!mounted || request != _request) return;
      setState(() => _rows = rows);
      try {
        final status = await _api.get<Map<String, dynamic>>(
          '${_path}readiness/', queryParameters: {'month': month},
          parser: (raw) => Map<String, dynamic>.from(raw as Map));
        if (status['success'] != true || status['month'] != month) {
          throw const FormatException('Invalid readiness response.');
        }
        if (mounted && request == _request) setState(() => _readiness = status);
      } catch (_) {
        if (mounted && request == _request) {
          setState(() => _readinessError = 'Statement readiness unavailable.');
        }
      }
    } catch (_) {
      if (mounted && request == _request) {
        setState(() => _error = 'Unable to load monthly statements.');
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _download(Map<String, dynamic> row) async {
    final id = int.tryParse('${row['id']}');
    if (id == null || id <= 0 || _downloading) return;
    final box = context.findRenderObject();
    final origin = box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : const Rect.fromLTWH(0, 0, 1, 1);
    setState(() => _downloading = true);
    try {
      final bytes = await _api.getPdf('$_path$id/preview.pdf');
      if (!mounted) return;
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'application/pdf')],
        fileNameOverrides: ['monthly-commercial-draft-$id.pdf'],
        sharePositionOrigin: origin,
      ));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Statement PDF unavailable.')));
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Widget _invoice(dynamic value) {
    if (value is Map && value['recorded'] == true) {
      return Text('External invoice: ${value['number'] ?? '—'} · ${value['issued_on'] ?? '—'}');
    }
    return const Text('No external invoice recorded.');
  }

  @override
  Widget build(BuildContext context) {
    final status = _readiness;
    return Scaffold(
      appBar: AppBar(title: const Text('Monthly Statements')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: WorkspaceLayout.pagePadding(context, maxWidth: 800),
          children: [
            const WorkspaceSection(title: 'Commercial statements',
              icon: Icons.description_outlined,
              subtitle: 'Accounting-reviewed closed drafts. Not tax invoices.'),
            Row(children: [
              IconButton(onPressed: _loading ? null : () {
                _month = DateTime(_month.year, _month.month - 1);
                _load();
              }, icon: const Icon(Icons.chevron_left)),
              Expanded(child: Text(_monthKey, textAlign: TextAlign.center)),
              IconButton(onPressed: _loading || _monthKey ==
                '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}' ? null : () {
                _month = DateTime(_month.year, _month.month + 1);
                _load();
              }, icon: const Icon(Icons.chevron_right)),
            ]),
            if (_loading || _downloading) const LinearProgressIndicator(),
            if (_error != null) Text(_error!),
            if (_readinessError != null) Text(_readinessError!),
            if (status != null) Card(child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(status['download_available'] == true ? 'Reviewed draft available' : 'Not ready'),
                Text('Recorded orders: ${status['orders_count'] ?? '—'}'),
                Text('Fulfilled orders: ${status['fulfilled_orders_count'] ?? '—'} (not necessarily settled)'),
                Text('Billing details: ${status['billing_details_complete'] == true ? 'provided' : 'incomplete'}'),
                if (status['blockers'] is List)
                  for (final blocker in (status['blockers'] as List).whereType<Map>())
                    Text('• ${blocker['detail'] ?? ''}'),
                _invoice(status['external_invoice']),
              ]),
            )),
            const SizedBox(height: 16),
            Text('Closed monthly statements', style: Theme.of(context).textTheme.titleLarge),
            if (!_loading && _error == null && _rows.isEmpty)
              const Text('No closed monthly statements available.'),
            for (final row in _rows) Card(child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${row['month'] ?? '—'} · Commercial draft',
                  style: Theme.of(context).textTheme.titleMedium),
                Text('${row['included_count'] ?? '—'} orders · ${row['currency'] ?? '—'} ${row['total'] ?? '—'}'),
                _invoice(row['external_invoice']),
                const SizedBox(height: 8),
                OutlinedButton.icon(onPressed: _downloading ? null : () => _download(row),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Share draft PDF')),
              ]),
            )),
          ],
        ),
      ),
    );
  }
}
