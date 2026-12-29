import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/material.dart';

typedef _ContourKey = (int qw, int qh, ShapeBorder outline, bool composer);
typedef _Profile = double Function(int k, double t);

/// Static coastal surf-foam painter rendered inside a clipped GlassSurface.
class SurfFoamPainter extends CustomPainter {
  /// Creates a surf-foam painter for [outline].
  const SurfFoamPainter({
    required this.dark,
    required this.outline,
    required this.composer,
  });

  /// Whether dark sea-slate palette is active.
  final bool dark;

  /// Outer contour of the enclosing GlassSurface.
  final ShapeBorder outline;

  /// Whether shallow-shoal caustics may be drawn for an input composer.
  final bool composer;

  // Quantize to a quarter point to reuse paths during small layout shifts.
  static final LinkedHashMap<_ContourKey, _SurfGeometry> _cache =
      LinkedHashMap<_ContourKey, _SurfGeometry>();

  static _SurfGeometry _resolve(Size size, ShapeBorder shape, bool isComposer) {
    final qw = (size.width * 4).round();
    final qh = (size.height * 4).round();
    final key = (qw, qh, shape, isComposer);
    final hit = _cache.remove(key);
    if (hit != null) return _cache[key] = hit;
    if (_cache.length >= 24) _cache.remove(_cache.keys.first);
    return _cache[key] = _buildGeometry(
      Size(qw / 4.0, qh / 4.0),
      shape,
      isComposer,
    );
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || size.shortestSide < 10) return;
    if (!size.width.isFinite || !size.height.isFinite) return;
    final g = _resolve(size, outline, composer);
    if (g.empty) return;
    final rim = dark
        ? const [Color(0x006AD0D8), Color(0x3E499BA3), Color(0x623E8991)]
        : const [Color(0x006CB4B8), Color(0x485CA7AC), Color(0x724B979D)];
    final brush = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final rimShader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: rim,
      stops: const [0.0, 0.33, 1.0],
    ).createShader(Offset.zero & size);

    void drawLayer(
      Path path,
      int rgba, [
      double dx = 0,
      double dy = 0,
      double blur = 0,
      double stroke = 0,
    ]) {
      brush
        ..color = Color(rgba)
        ..style = stroke > 0 ? PaintingStyle.stroke : PaintingStyle.fill
        ..strokeWidth = stroke
        ..maskFilter = blur > 0
            ? MaskFilter.blur(BlurStyle.normal, blur)
            : null;
      if (dx == 0 && dy == 0) {
        canvas.drawPath(path, brush);
        return;
      }
      canvas
        ..save()
        ..translate(dx, dy)
        ..drawPath(path, brush)
        ..restore();
    }

    if (g.hasCaustics) {
      drawLayer(g.caustics, dark ? 0x107AD6DE : 0x46FFFFFF, 0, 0, 3.0);
      if (!dark) drawLayer(g.caustics, 0x1252A2A8, 0.4, 1.5, 3.0);
    }
    if (!dark) drawLayer(g.wash, 0x205AA8AE, 0, 0, 1.6);
    canvas.drawPath(
      g.outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = rimShader,
    );

    if (!dark) drawLayer(g.crest, 0x2A48989E, 0, 0.7);
    drawLayer(g.crest, dark ? 0x84E4FBFC : 0xF4FFFFFF);
    drawLayer(g.lowerEdge, dark ? 0x366CC8D0 : 0x3E56A5AB, 0, 0, 0.75);
    drawLayer(g.lowerEdge, dark ? 0x38D6F8FA : 0xBEFFFFFF, 0, -0.45);
    if (dark) {
      drawLayer(g.upperEdge, 0x246AC8D0, 0, 0, 0.8);
      drawLayer(g.upperEdge, 0x8EE8FCFD);
      drawLayer(g.ribbons, 0x2278D4DC);
      drawLayer(g.spines, 0x94E6FCFD, 0, 0, 0, 0.86);
    } else {
      drawLayer(g.upperEdge, 0x4E429298, 0.25, 0.85);
      drawLayer(g.upperEdge, 0xF7FFFFFF);
      drawLayer(g.ribbons, 0x3C45949A, 0.35, 1.15, 0.85);
      drawLayer(g.ribbons, 0x523D8D94, 0.24, 0.75);
      drawLayer(g.ribbons, 0xFAFFFFFF);
      drawLayer(g.cells, 0x4C419096, 0.3, 0.82, 0, 0.95);
      drawLayer(g.pearls, 0x52408F95, 0.28, 0.74);
      drawLayer(g.spray, 0x3E47959B, 0.2, 0.55);
    }
    drawLayer(g.cells, dark ? 0x1478D6DE : 0x3059A7AD);
    drawLayer(
      g.cells,
      dark ? 0x82DDF9FB : 0xF8FFFFFF,
      0,
      0,
      0,
      dark ? 0.76 : 1.06,
    );
    drawLayer(g.glints, dark ? 0xAAF0FEFF : 0xFFFFFFFF);
    drawLayer(g.pearls, dark ? 0x8EE2FAFC : 0xFAFFFFFF);
    drawLayer(g.spray, dark ? 0x60CCF6F8 : 0xEEFFFFFF);
  }

  @override
  bool shouldRepaint(covariant SurfFoamPainter oldDelegate) =>
      oldDelegate.dark != dark ||
      oldDelegate.composer != composer ||
      oldDelegate.outline != outline;
}

/// Paths are generated once per outline and shared by both brightness modes.
class _SurfGeometry {
  _SurfGeometry(this.outer);
  final Path outer;
  bool empty = true;
  bool hasCaustics = false;
  final caustics = Path();
  final wash = Path();
  final crest = Path();
  final lowerEdge = Path();
  final upperEdge = Path();
  final ribbons = Path();
  final spines = Path();
  final cells = Path();
  final glints = Path();
  final pearls = Path();
  final spray = Path();
}

_SurfGeometry _buildGeometry(Size size, ShapeBorder outline, bool composer) {
  final rect = Offset.zero & size;
  final outer = outline.getOuterPath(rect, textDirection: TextDirection.ltr);
  final g = _SurfGeometry(outer);
  final metrics = outer.computeMetrics().toList();
  if (metrics.isEmpty) return g;
  final best = metrics.reduce((a, b) => a.length >= b.length ? a : b);
  final length = best.length;
  if (length < 24) return g;
  final n = _clampI((length / 2.0).round(), 128, 920);
  Offset sample(int i) =>
      best.getTangentForOffset(length * i / n)?.position ?? Offset.zero;
  // Normalize the winding so inward normals always point into the control.
  final raw = List<Offset>.generate(n, sample);
  var area2 = 0.0;
  for (var i = 0; i < n; i++) {
    area2 += raw[i].dx * raw[(i + 1) % n].dy - raw[(i + 1) % n].dx * raw[i].dy;
  }
  final points = area2 >= 0 ? raw : raw.reversed.toList();
  final scale = _clamp(size.shortestSide / 52.0, 0.5, 1.24);
  final step = length / n;
  final tangents = List<Offset>.filled(n, Offset.zero);
  final normals = List<Offset>.filled(n, Offset.zero);
  final safe = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    final d1 = points[(i + 1) % n] - points[(i + n - 1) % n];
    final d2 = points[(i + 2) % n] - points[(i + n - 2) % n];
    final t = _unit(d1 * 2.0 + d2);
    final nv = Offset(-t.dy, t.dx);
    tangents[i] = t;
    normals[i] = nv;
    final sh = _clamp(nv.dx.abs() * nv.dy.abs() * 4.0, 0.0, 1.0);
    final shW = sh * (nv.dy > 0 ? 3.4 : 1.85);
    safe[i] = scale * (4.2 + 1.8 * math.max(0.0, nv.dy) + shW);
  }
  g.empty = false;
  final rng = math.Random(composer ? 0x53555246 : 0x464F414D);
  int wrap(int k) => k % n;
  double cornerWeight(int k) => _clamp(
    normals[wrap(k)].dx.abs() * math.max(0.0, normals[wrap(k)].dy) * 4.0,
    0.0,
    1.0,
  );
  Offset inset(int k, double d) => points[wrap(k)] + normals[wrap(k)] * d;
  void dot(Path layer, Offset c, double r) =>
      layer.addOval(Rect.fromCircle(center: c, radius: r));

  void smoothLoop(Path p, List<Offset> ls) {
    final m0 = (ls.last + ls.first) * 0.5;
    p.moveTo(m0.dx, m0.dy);
    for (var i = 0; i < ls.length; i++) {
      final m = (ls[i] + ls[(i + 1) % ls.length]) * 0.5;
      p.quadraticBezierTo(ls[i].dx, ls[i].dy, m.dx, m.dy);
    }
    p.close();
  }

  void ribbon(
    Path layer,
    int a,
    int b,
    _Profile depth,
    _Profile halfWidth, [
    bool spine = false,
  ]) {
    final count = b - a;
    if (count < 3) return;
    final outerPoints = <Offset>[];
    final inner = <Offset>[];
    final mid = <Offset>[];
    for (var k = a; k <= b; k++) {
      final t = (k - a) / count;
      final c = inset(k, depth(k, t));
      final normal = normals[wrap(k)] * halfWidth(k, t);
      mid.add(c);
      outerPoints.add(c - normal);
      inner.add(c + normal);
    }
    if (spine) g.spines.addPolygon(mid, false);
    smoothLoop(layer, [...outerPoints, ...inner.reversed]);
  }

  // Find the longest continuous section, including one crossing the path seam.
  (int, int) longestRun(bool Function(int i) ok) {
    var seam = 0;
    while (seam < n && ok(seam)) {
      seam++;
    }
    var bestStart = 0;
    var bestEnd = 0;
    var start = seam;
    for (var k = seam; k <= seam + n; k++) {
      if (!ok(k % n)) {
        start = k + 1;
      } else if (k - start > bestEnd - bestStart) {
        bestStart = start;
        bestEnd = k;
      }
    }
    return (bestStart, bestEnd);
  }

  void swash(int a, int b, double strength, [double extra = 0]) {
    final phase = rng.nextDouble() * math.pi * 2;
    final base = (1.85 + rng.nextDouble() * 0.75) * scale + extra;
    final bow = (2.05 + rng.nextDouble() * 1.55) * scale * strength;
    double depth(int k, double t) {
      final v =
          base +
          bow * _arch(t, 0.82) +
          0.44 * scale * math.sin(t * 7.4 + phase);
      return _clamp(v, 1.45 * scale, safe[wrap(k)] - 0.85);
    }

    final ws = _clamp(scale, 0.8, 1.15);
    double wid(int k, double t) => (0.3 + 0.8 * strength * _arch(t, 0.7)) * ws;
    ribbon(g.ribbons, a, b, depth, wid, true);
    if (extra > 0) return;
    for (final off in const [-3, -1, 1, 3]) {
      final k = (off < 0 ? a : b) + off;
      final p = off.abs() ~/ 2;
      final d = _clamp(
        base + 0.48 * p * scale,
        1.35 * scale,
        safe[wrap(k)] - 0.8,
      );
      dot(
        g.pearls,
        inset(k, d),
        (1.18 - p * 0.28) * scale * (0.7 + 0.3 * strength),
      );
    }
    for (var i = 0; i < (5 + 7 * strength).round(); i++) {
      final t = rng.nextDouble();
      final k = a + ((b - a) * t).round();
      final jitter = (rng.nextDouble() - 0.38) * 2.1 * scale;
      final d = _clamp(depth(k, t) + jitter, 1.1 * scale, safe[wrap(k)] - 0.5);
      dot(g.spray, inset(k, d), (0.38 + rng.nextDouble() * 0.32) * scale);
    }
  }

  void cluster(int centerIndex, int count, double strength) {
    final clearance = safe[wrap(centerIndex)];
    final r0 = _clamp(1.95 * scale * strength, 0.9, (clearance - 1.8) * 0.38);
    if (r0 < 0.75) return;
    final d0 = _clamp(2.55 * scale + r0, r0 + 1.0, clearance - r0 - 0.3);
    final fl = rng.nextBool() ? 1.0 : -1.0;
    const rx = [0.0, 1.72, -1.68, 0.78, -0.72, 3.05];
    const ry = [0.0, -0.18, 0.15, 1.32, -1.15, 0.22];
    const rs = [1.0, 0.82, 0.78, 0.68, 0.62, 0.56];
    for (var i = 0; i < count && i < 6; i++) {
      final r = _clamp(r0 * rs[i] * (0.94 + rng.nextDouble() * 0.12), 0.7, r0);
      final ds = (rx[i] * fl + (rng.nextDouble() - 0.5) * 0.22) * r0;
      final k = wrap(centerIndex + (ds / step).round());
      final depth = d0 + (ry[i] + (rng.nextDouble() - 0.5) * 0.18) * r0;
      if (depth < r + 0.8 || depth > safe[k] - r - 0.2) continue;
      final c = points[k] + normals[k] * depth;
      final u1 = tangents[k] * (r * 1.21);
      final v1 = normals[k] * (r * 0.98);
      final phase = rng.nextDouble() * 6.0;
      Offset cellPt(int m) {
        final a = m * math.pi * 0.25;
        final wb = 1.0 + 0.035 * math.sin(m * 2.1 + phase);
        return c + (u1 * math.cos(a) + v1 * math.sin(a)) * wb;
      }

      smoothLoop(g.cells, List<Offset>.generate(8, cellPt));
      if (r >= 1.25) dot(g.glints, c - u1 * 0.22 - v1 * 0.3, r * 0.23);
    }
  }

  final top = longestRun((i) => normals[i].dy > -0.22);
  final topLen = top.$2 - top.$1;
  if (topLen >= 6) {
    final tr = (topLen * 0.07).round();
    double tWid(int k, double t) => 0.58 * _arch(t, 0.6);
    ribbon(g.crest, top.$1 + tr, top.$2 - tr, (k, t) => 0.55, tWid);
    double uDep(int k, double t) =>
        scale *
        (1.48 + 0.85 * cornerWeight(k) + 0.26 * math.sin(k * 0.17 + 0.7));
    double uWid(int k, double t) =>
        (0.66 + 0.18 * cornerWeight(k)) * _arch(t, 0.55);
    ribbon(g.upperEdge, top.$1, top.$2, uDep, uWid);
    final ik = _clampI((topLen * 0.04).round(), 1, 10);
    double lDep(int k, double t) {
      final wv =
          3.55 + 1.85 * cornerWeight(k) + 0.52 * math.sin(k * 0.13 + 2.1);
      return math.min(
        safe[wrap(k)] * 0.76,
        scale * (wv + 0.26 * math.cos(k * 0.25)),
      );
    }

    ribbon(
      g.lowerEdge,
      top.$1 + ik,
      top.$2 - ik,
      lDep,
      (k, t) => _arch(t, 0.65),
    );
  }
  final bottom = longestRun((i) => normals[i].dy < -0.28);
  if (bottom.$2 - bottom.$1 >= 6) {
    double bDep(int k, double t) =>
        scale *
        (1.7 + 0.5 * normals[wrap(k)].dx.abs() + 0.24 * math.sin(k * 0.16));
    ribbon(
      g.lowerEdge,
      bottom.$1,
      bottom.$2,
      bDep,
      (k, t) => 0.72 * _arch(t, 0.6),
    );
  }

  final shelf = _clamp(16.0 + size.width * 0.04, 16.0, 50.0);
  final cx = size.width * 0.5;
  final cy = size.height * 0.5;
  final cornerLimit = (length * 0.23 / step).round();
  // Each corner supplies its quadrant, strength and reach on either side.
  for (final (sx, sy, strength, before, after) in [
    (-1.0, -1.0, 1.0, 10 * scale, shelf),
    (1.0, -1.0, 0.94, shelf * 0.92, 12 * scale),
    (1.0, 1.0, 0.56, 8 * scale, 15 * scale),
    (-1.0, 1.0, 0.52, 14 * scale, 8 * scale),
  ]) {
    final core = longestRun((i) {
      if ((points[i].dx - cx) * sx < -2 || (points[i].dy - cy) * sy < -2) {
        return false;
      }
      return -normals[i].dx * sx > 0.14 && -normals[i].dy * sy > 0.14;
    });
    if (core.$2 <= core.$1) continue;
    var a = core.$1 - (before / step).round();
    var b = core.$2 + (after / step).round();
    if (b - a > cornerLimit) {
      a = (a + b - cornerLimit) ~/ 2;
      b = a + cornerLimit;
    }
    final span = b - a;
    if (span < 6) continue;
    if (sy < 0) {
      double wWid(int k, double t) => 2.1 * scale * _arch(t, 0.7);
      ribbon(g.wash, a, b, (k, t) => 2.4 * scale, wWid);
    }
    final j1 = 0.41 + (rng.nextDouble() - 0.5) * 0.08;
    final j2 = 0.75 + (rng.nextDouble() - 0.5) * 0.06;
    final segments = sy < 0
        ? [(0.0, j1 + 0.05, 1.0), (j1 - 0.03, j2, 0.92), (j2 + 0.04, 1.0, 0.76)]
        : const [(0.0, 0.52, 0.95), (0.58, 1.0, 0.8)];
    for (final (start, end, weight) in segments) {
      final sa = a + (span * start).round();
      final sb = a + (span * end).round();
      if (sb - sa >= 4) swash(sa, sb, strength * weight);
    }
    if (sy < 0 && span >= 12) {
      final ea = a + (span * 0.22).round();
      swash(ea, a + (span * 0.58).round(), strength * 0.58, 1.65 * scale);
    }
    for (final f in sy < 0 ? [j1, j2 + 0.02] : const [0.5]) {
      cluster(a + (span * f).round(), sy < 0 ? 6 : 3, strength);
    }
  }

  if (size.width >= 120 && topLen > 40) {
    final count = size.width >= 420 ? 3 : (size.width >= 240 ? 2 : 1);
    for (var i = 0; i < count; i++) {
      final rawF = (i + 1) / (count + 1) + (rng.nextDouble() - 0.5) * 0.1;
      final mid = top.$1 + (topLen * _clamp(rawF, 0.24, 0.76)).round();
      final h = ((10.0 + rng.nextDouble() * 9.0) / step).round();
      swash(mid - h, mid + h, 0.68);
    }
  }

  g.hasCaustics = composer && size.width >= 120 && size.height >= 40;
  if (g.hasCaustics) {
    for (var b = 0; b < (size.height >= 84 ? 3 : 2); b++) {
      final x0 = size.width * (b.isEven ? 0.12 : 0.56);
      final y0 = size.height * (0.3 + b * 0.22);
      final phase = rng.nextDouble() * math.pi * 2;
      final ws = size.height >= 84 ? 1.2 : 0.9;
      smoothLoop(
        g.caustics,
        List<Offset>.generate(16, (i) {
          final upper = i < 8;
          final t = (upper ? i : 15 - i) / 7;
          final y = y0 + math.sin(t * 4.2 + phase) * (size.height * 0.06);
          final wd = (1.6 + 2.0 * _arch(t, 0.7)) * ws * (upper ? -1 : 1);
          return Offset(x0 + size.width * 0.28 * t, y + wd);
        }),
      );
    }
  }
  return g;
}

Offset _unit(Offset v) {
  final d = v.distance;
  return d > 1e-6 ? Offset(v.dx / d, v.dy / d) : const Offset(1, 0);
}

double _arch(double t, double e) =>
    math.pow(math.max(0.0, math.sin(math.pi * t)), e).toDouble();
double _clamp(double v, double lo, double hi) =>
    hi <= lo ? lo : (v < lo ? lo : (v > hi ? hi : v));
int _clampI(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);
