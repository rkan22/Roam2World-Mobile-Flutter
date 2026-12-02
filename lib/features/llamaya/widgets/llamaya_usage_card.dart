import 'package:material_ui/material_ui.dart';

import '../llamaya_line.dart';
import '../llamaya_usage.dart';
import '../llamaya_lines_repository.dart';

class LlamayaUsageCard extends StatefulWidget {
  const LlamayaUsageCard({super.key, required this.line, this.repository});

  final LlamayaLine line;
  final LlamayaLinesRepository? repository;

  @override
  State<LlamayaUsageCard> createState() => _LlamayaUsageCardState();
}

class _LlamayaUsageCardState extends State<LlamayaUsageCard> {
  late final LlamayaLinesRepository _repository;
  late Future<LlamayaUsage> _usage;

  @override
  void initState() {
    super.initState();

    _repository = widget.repository ?? LlamayaLinesRepository();

    _usage = _repository.fetchUsage(widget.line);
  }

  @override
  void didUpdateWidget(covariant LlamayaUsageCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.line.reference != widget.line.reference) {
      _usage = _repository.fetchUsage(widget.line);
    }
  }

  void _refresh() {
    setState(() {
      _usage = _repository.fetchUsage(widget.line);
    });
  }

  String _gb(double value) => '${value.toStringAsFixed(2)} GB';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const primary = Color(0xFF03A9F4);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: FutureBuilder<LlamayaUsage>(
          key: ValueKey(widget.line.reference),
          future: _usage,
          builder: (context, snapshot) {
            final loading = snapshot.connectionState == ConnectionState.waiting;

            final data = loading ? null : snapshot.data;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.data_usage_rounded, color: primary),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Data usage',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: loading ? null : _refresh,
                      icon: const Icon(Icons.refresh_rounded),
                      tooltip: 'Refresh usage',
                    ),
                  ],
                ),
                if (loading) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  const Text('Checking operator usage...'),
                ] else if (snapshot.hasError || data == null) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Usage temporarily unavailable',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  const Text('Verified usage could not be retrieved.'),
                  TextButton(
                    onPressed: _refresh,
                    child: const Text('Try again'),
                  ),
                ] else ...[
                  const SizedBox(height: 12),
                  Text('Remaining data', style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 4),
                  Text(
                    _gb(data.remainingGb),
                    style: const TextStyle(
                      color: primary,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text('of ${_gb(data.totalGb)}'),
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: LinearProgressIndicator(
                      value: data.remainingRatio,
                      minHeight: 10,
                      color: primary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(child: _metric('Used data', _gb(data.usedGb))),
                      Expanded(
                        child: _metric(
                          'Remaining',
                          '${(data.remainingRatio * 100).toStringAsFixed(0)}%',
                        ),
                      ),
                      Expanded(
                        child: _metric('Days left', '${data.daysRemaining}'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const Divider(),
                  const SizedBox(height: 8),
                  Text('${data.packageCount} active data package(s)'),
                  const SizedBox(height: 6),
                  Text(
                    'Next expiry: '
                    '${data.firstExpiry.toLocal().toIso8601String().substring(0, 10)}',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Final expiry: '
                    '${data.latestExpiry.toLocal().toIso8601String().substring(0, 10)}',
                  ),
                  const SizedBox(height: 14),
                  const Row(
                    children: [
                      Icon(
                        Icons.verified_outlined,
                        color: Colors.green,
                        size: 18,
                      ),
                      SizedBox(width: 6),
                      Expanded(child: Text('Verified operator usage')),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}
