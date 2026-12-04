import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../shared/widgets/r2w_bottom_nav.dart';

class PublicEsimPreviewScreen extends StatefulWidget {
  const PublicEsimPreviewScreen({super.key});

  @override
  State<PublicEsimPreviewScreen> createState() =>
      _PublicEsimPreviewScreenState();
}

class _PublicEsimPreviewScreenState extends State<PublicEsimPreviewScreen> {
  final _api = ApiClient();
  static const _root = '/api/v1/mobile/public/esim/';
  static final _code = RegExp(r'^R2W-ESIM-[0-9A-F]{32}$');
  static const _operators = [
    'All', 'Orange Europe', 'Orange World', 'Orange Balkans', 'Vodafone',
    'Vodafone Business Pro', 'Pluscell', 'Pluscell Lite', 'KPN Europe',
    'Turkcell', 'Llamaya', 'MasOrange', 'CTExcel', 'MTEL', 'Movistar',
  ];
  String _operator = 'All';
  int _offset = 0;
  int _revision = 0;
  bool _loading = true;
  bool _hasMore = false;
  bool _error = false;
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final revision = ++_revision;
    setState(() {
      _loading = true;
      _error = false;
      _rows = [];
    });
    try {
      final data = await _api.get<Map<String, dynamic>>(
        '${_root}catalog/',
        queryParameters: {
          'display_provider': _operator.toLowerCase(),
          'limit': 40,
          'offset': _offset,
        },
        parser: (value) => Map<String, dynamic>.from(value as Map),
      );
      if (data['success'] != true || data['data'] is! List) {
        throw const FormatException('Catalog unavailable');
      }
      final rows = (data['data'] as List).map((value) {
        final item = Map<String, dynamic>.from(value as Map);
        if (!_code.hasMatch(item['product_code']?.toString() ?? '')) {
          throw const FormatException('Invalid product');
        }
        return <String, dynamic>{
          for (final key in [
            'product_code', 'display_brand', 'data_gb', 'data_unlimited',
            'validity_days', 'price', 'currency', 'is_price_visible',
          ]) key: item[key],
        };
      }).toList();
      if (!mounted || revision != _revision) return;
      setState(() {
        _rows = rows;
        _hasMore = data['has_more'] == true;
      });
    } catch (_) {
      if (mounted && revision == _revision) setState(() => _error = true);
    } finally {
      if (mounted && revision == _revision) setState(() => _loading = false);
    }
  }

  Future<void> _quote(String code) async {
    if (!_code.hasMatch(code)) return;
    final revision = _revision;
    try {
      final result = await _api.post<Map<String, dynamic>>(
        '${_root}quote/',
        data: {'product_code': code},
        parser: (value) => Map<String, dynamic>.from(value as Map),
      );
      if (!mounted || revision != _revision) return;
      final item = result['product'];
      if (result['success'] != true || item is! Map ||
          item['product_code'] != code) {
        throw const FormatException('Quote unavailable');
      }
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Paket fiyatı'),
          content: Text(
            '${item['display_brand']}\n'
            '${item['price'] ?? '—'} ${item['currency'] ?? ''}\n'
            'Önizleme: satın alma kapalı.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Kapat'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted && revision == _revision) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Fiyat alınamadı.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('eSIM Katalog')),
    bottomNavigationBar: const R2WBottomNav(selectedIndex: 1),
    body: RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Önizleme · Satın alma kapalı'),
          DropdownButton<String>(
            isExpanded: true,
            value: _operator,
            items: _operators.map((name) => DropdownMenuItem(
              value: name, child: Text(name == 'All' ? 'Tüm operatörler' : name),
            )).toList(),
            onChanged: (value) {
              if (value == null) return;
              _operator = value;
              _offset = 0;
              _load();
            },
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error) const Text('Katalog alınamadı. Yenileyin.'),
          if (!_loading && !_error && _rows.isEmpty)
            const Text('Paket bulunamadı.'),
          for (final item in _rows)
            Card(
              child: ListTile(
                title: Text('${item['display_brand'] ?? ''}'),
                subtitle: Text(
                  '${item['data_unlimited'] == true ? 'Unlimited' : '${item['data_gb'] ?? '—'} GB'} · '
                  '${item['validity_days'] ?? '—'} gün\n'
                  '${item['is_price_visible'] == true ? '${item['price']} ${item['currency']}' : '—'}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _quote(item['product_code'] as String),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: _loading || _offset == 0 ? null : () {
                  _offset -= 40;
                  _load();
                },
                child: const Text('Önceki'),
              ),
              TextButton(
                onPressed: _loading || !_hasMore ? null : () {
                  _offset += 40;
                  _load();
                },
                child: const Text('Sonraki'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
