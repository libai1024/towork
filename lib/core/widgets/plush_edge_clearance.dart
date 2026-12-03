part of 'plush_edge.dart';

/// Keeps the widened paint layer out of occupied layout without reserving room
/// or escaping any ancestor clip. Runs at parent paint, not every pile tick.
class _ExteriorClearance extends SingleChildRenderObjectWidget {
  const _ExteriorClearance({
    required this.faceBox,
    required this.bleed,
    required super.child,
  });

  final RenderBox Function() faceBox;
  final double bleed;

  @override
  _RenderExteriorClearance createRenderObject(BuildContext context) =>
      _RenderExteriorClearance(faceBox, bleed);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderExteriorClearance renderObject,
  ) {
    renderObject.faceBox = faceBox;
    renderObject.bleed = bleed;
  }
}

class _RenderExteriorClearance extends RenderProxyBox {
  _RenderExteriorClearance(this.faceBox, this.bleed);

  RenderBox Function() faceBox;
  double bleed;

  @override
  void paint(PaintingContext context, Offset offset) {
    final bounds = Offset.zero & size;
    final face = bounds.deflate(bleed);
    Path? clearance;
    // Only local siblings can share the immediate gutter. Larger overlapping
    // Stack backgrounds (including the route surface) are not neighbors.
    RenderObject branch = faceBox();
    for (var depth = 0; depth < 24; depth++) {
      final host = branch.parent;
      if (host == null) break;
      final hostClip = host.describeApproximatePaintClip(branch);
      if (hostClip != null) {
        final clip = MatrixUtils.transformRect(
          host.getTransformTo(this),
          hostClip,
        );
        if (!clip.isFinite) return;
        if (!clip.contains(bounds.topLeft) ||
            !clip.contains(bounds.bottomRight - const Offset(.001, .001))) {
          clearance ??= Path()..addRect(bounds);
          clearance = Path.combine(
            PathOperation.intersect,
            clearance!,
            Path()..addRect(clip),
          );
        }
      }
      host.visitChildren((neighbor) {
        if (identical(neighbor, branch) ||
            neighbor is! RenderBox ||
            !neighbor.hasSize ||
            neighbor.paintBounds.isEmpty ||
            (neighbor is RenderOffstage && neighbor.offstage)) {
          return;
        }
        final occupied = MatrixUtils.transformRect(
          neighbor.getTransformTo(this),
          neighbor.paintBounds,
        );
        if (!occupied.isFinite ||
            occupied.contains(face.center) ||
            !occupied.overlaps(bounds)) {
          return;
        }
        // Two decorated neighbors divide a narrow gap rather than piling
        // over one another. This also protects undecorated adjoining controls.
        final separation = math.max(
          math.max(face.left - occupied.right, occupied.left - face.right),
          math.max(face.top - occupied.bottom, occupied.top - face.bottom),
        );
        final gutter = occupied.inflate(math.max(0, separation / 2));
        clearance ??= Path()..addRect(bounds);
        clearance = Path.combine(
          PathOperation.difference,
          clearance!,
          Path()..addRect(gutter),
        );
      });
      branch = host;
    }
    if (clearance case final available?) {
      layer = context.pushClipPath(
        needsCompositing,
        offset,
        bounds,
        available,
        super.paint,
        clipBehavior: Clip.hardEdge,
        oldLayer: layer as ClipPathLayer?,
      );
    } else {
      layer = null;
      super.paint(context, offset);
    }
  }
}
