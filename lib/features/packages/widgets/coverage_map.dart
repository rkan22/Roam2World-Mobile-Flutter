import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _included = Color(0xFF03A9F4);
const _reference = Color(0xFFF59E0B);
const _asset = 'assets/images/products/coverage_boundaries.json';

class _CountryShape {
  const _CountryShape(this.code, this.name, this.path);
  final String code, name;
  final Path path;
}

// Equirectangular projection. The asset contains simplified Natural Earth polygons,
// including interior rings. Coordinates are kept in a stable 360 x 180 canvas.
Future<List<_CountryShape>> _loadShapes() async {
  final raw = jsonDecode(await rootBundle.loadString(_asset)) as List;
  final result = <_CountryShape>[];
  for (final item in raw) {
    final entry = item as List;
    final path = Path()..fillType = PathFillType.evenOdd;
    for (final polygon in entry[2] as List) {
      for (final ring in polygon as List) {
        final points = ring as List;
        if (points.length < 3) continue;
        for (var i = 0; i < points.length; i++) {
          final p = points[i] as List;
          final x = (p[0] as num).toDouble() + 180;
          final y = 90 - (p[1] as num).toDouble();
          if (i == 0) { path.moveTo(x, y); } else { path.lineTo(x, y); }
        }
        path.close();
      }
    }
    result.add(_CountryShape(entry[0] as String, entry[1] as String, path));
  }
  return result;
}

class CoverageMap extends StatefulWidget {
  const CoverageMap({super.key, required this.countries, required this.reference});
  final Map<String, String> countries;
  final bool reference;

  @override
  State<CoverageMap> createState() => _CoverageMapState();
}

class _CoverageMapState extends State<CoverageMap> {
  late final Future<List<_CountryShape>> _shapes = _loadShapes();
  final _transform = TransformationController();
  String? _selected;
  Size _size = Size.zero;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _zoom(double factor) {
    final old = _transform.value;
    final scale = old.getMaxScaleOnAxis();
    final target = (scale * factor).clamp(1.0, 8.0).toDouble();
    if (_size.isEmpty || target == scale) return;
    final center = Offset(_size.width / 2, _size.height / 2);
    final scene = _transform.toScene(center);
    final x = (center.dx - scene.dx * target).clamp(_size.width * (1 - target), 0.0).toDouble();
    final y = (center.dy - scene.dy * target).clamp(_size.height * (1 - target), 0.0).toDouble();
    final matrix = Matrix4.diagonal3Values(target, target, 1);
    matrix.setTranslationRaw(x, y, 0);
    _transform.value = matrix;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highlight = widget.reference ? _reference : _included;
    final neutral = dark ? const Color(0xFF596B7D) : const Color(0xFFCBD5E1);
    final ocean = dark ? const Color(0xFF101E2F) : const Color(0xFFEFF6FA);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FutureBuilder<List<_CountryShape>>(future: _shapes, builder: (context, snapshot) {
        if (snapshot.hasError) return const Padding(padding: EdgeInsets.all(16), child: Text('Map unavailable. Use the country list.'));
        if (!snapshot.hasData) return const SizedBox(height: 180, child: Center(child: CircularProgressIndicator()));
        final shapes = snapshot.data!;
        return LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = math.max(180.0, width * .5);
          _size = Size(width, height);
          final sx = width / 360;
          final sy = height / 180;
          return SizedBox(height: height, child: Stack(children: [
            ColoredBox(color: ocean, child: InteractiveViewer(
              transformationController: _transform,
              minScale: 1, maxScale: 8,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (event) {
                  final p = Offset(event.localPosition.dx / sx, event.localPosition.dy / sy);
                  for (final shape in shapes.reversed) {
                    if (shape.path.contains(p)) {
                      final listed = widget.countries.containsKey(shape.code);
                      setState(() => _selected = '${widget.countries[shape.code] ?? shape.name} · ${listed ? (widget.reference ? 'Reference only' : 'Listed coverage') : 'Not listed'}');
                      return;
                    }
                  }
                  setState(() => _selected = null);
                },
                child: CustomPaint(size: _size, painter: _MapPainter(shapes, widget.countries.keys.toSet(), highlight, neutral, ocean)),
              ),
            )),
            Positioned(right: 8, top: 8, child: Material(
              color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(12),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Zoom in', visualDensity: VisualDensity.compact, onPressed: () => _zoom(1.6), icon: const Icon(Icons.add)),
                IconButton(tooltip: 'Zoom out', visualDensity: VisualDensity.compact, onPressed: () => _zoom(1 / 1.6), icon: const Icon(Icons.remove)),
                IconButton(tooltip: 'Reset map', visualDensity: VisualDensity.compact, onPressed: () => _transform.value = Matrix4.identity(), icon: const Icon(Icons.center_focus_strong, size: 18)),
              ]),
            )),
          ]));
        });
      }),
      if (_selected != null) Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: Text(_selected!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
      Padding(padding: const EdgeInsets.all(12), child: Wrap(spacing: 14, runSpacing: 6, children: [
        _Legend(color: highlight, text: widget.reference ? 'Reference only' : 'Listed coverage'),
        _Legend(color: neutral, text: 'Not listed'),
      ])),
      const Padding(padding: EdgeInsets.fromLTRB(12, 0, 12, 8), child: Text('Map: Natural Earth · Small territories may only appear in the country list.', style: TextStyle(fontSize: 10))),
    ]);
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
    const SizedBox(width: 6),
    Text(text, style: const TextStyle(fontSize: 11)),
  ]);
}

class _MapPainter extends CustomPainter {
  const _MapPainter(this.shapes, this.codes, this.highlight, this.neutral, this.ocean);
  final List<_CountryShape> shapes;
  final Set<String> codes;
  final Color highlight, neutral, ocean;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 360, size.height / 180);
    final fill = Paint()..style = PaintingStyle.fill;
    final border = Paint()..color = ocean..style = PaintingStyle.stroke..strokeWidth = .24;
    for (final shape in shapes) {
      fill.color = codes.contains(shape.code) ? highlight : neutral;
      canvas.drawPath(shape.path, fill);
      canvas.drawPath(shape.path, border);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MapPainter old) => old.shapes != shapes ||
      old.highlight != highlight || old.neutral != neutral || old.ocean != ocean ||
      old.codes.length != codes.length || !old.codes.containsAll(codes);
}
