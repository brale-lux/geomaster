import 'package:material_ui/material_ui.dart';

import '../core/theme/geomaster_theme.dart';
import '../data/models.dart';

/// Low-bandwidth schematic route: map nodes plotted by lat/lon (equirectangular) and joined in
/// level order. No basemap is drawn because no licensed boundary data exists yet; the panel says so.
/// Screen readers get an ordered list of stops instead of the drawing. Pinch to zoom.
class RouteMap extends StatelessWidget {
  const RouteMap({super.key, required this.levels});
  final List<CampaignLevel> levels;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final stops = levels.map((l) => '${l.number}. ${l.node.label} (${l.node.certainty})').join('; ');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        label: 'Route map with ${levels.length} stops in order: $stops',
        excludeSemantics: true,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(GeoRadii.lg),
            child: ColoredBox(
              color: GeoPalette.navyDeep,
              child: InteractiveViewer(
                maxScale: 6,
                child: CustomPaint(painter: _RoutePainter(levels), size: Size.infinite),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: GeoSpace.s6),
      Text('Schematic placeholder: points are approximate and await review; outer rings mark disputed '
          'or approximate locations. No basemap until licensed map data is added.',
          style: t.bodySmall),
    ]);
  }
}

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.levels);
  final List<CampaignLevel> levels;

  @override
  void paint(Canvas canvas, Size size) {
    if (levels.isEmpty) return;
    final lats = levels.map((l) => l.node.lat);
    final lons = levels.map((l) => l.node.lon);
    var minLat = lats.reduce((a, b) => a < b ? a : b), maxLat = lats.reduce((a, b) => a > b ? a : b);
    var minLon = lons.reduce((a, b) => a < b ? a : b), maxLon = lons.reduce((a, b) => a > b ? a : b);
    const pad = 6.0;
    minLat -= pad;
    maxLat += pad;
    minLon -= pad;
    maxLon += pad;
    Offset at(MapNode n) => Offset(
          (n.lon - minLon) / (maxLon - minLon) * size.width,
          (1 - (n.lat - minLat) / (maxLat - minLat)) * size.height,
        );

    final grid = Paint()
      ..color = GeoPalette.navyLine
      ..strokeWidth = 1;
    for (var i = 1; i < 6; i++) {
      canvas.drawLine(Offset(size.width * i / 6, 0), Offset(size.width * i / 6, size.height), grid);
      canvas.drawLine(Offset(0, size.height * i / 4), Offset(size.width, size.height * i / 4), grid);
    }
    final path = Path()..moveTo(at(levels.first.node).dx, at(levels.first.node).dy);
    for (final l in levels.skip(1)) {
      path.lineTo(at(l.node).dx, at(l.node).dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = GeoPalette.teal
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round);
    for (final l in levels) {
      final p = at(l.node);
      canvas.drawCircle(p, 4.5, Paint()..color = GeoPalette.gold);
      if (l.node.certainty != 'documented') {
        canvas.drawCircle(
            p,
            9,
            Paint()
              ..color = GeoPalette.alertRing
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5);
      }
    }
  }

  @override
  bool shouldRepaint(_RoutePainter old) => old.levels != levels;
}
