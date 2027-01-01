part of 'glass_surface.dart';

LinearGradient _winterFaceGradient({
  required bool dark,
  required bool full,
  required WinterHomePalette palette,
}) {
  if (dark) {
    final body = full ? palette.composer : palette.rail;
    final top = Color.lerp(body, palette.pile, full ? .44 : .46)!;
    final shoulder = Color.lerp(body, palette.pile, full ? .19 : .21)!;
    final deep = Color.lerp(body, palette.center, full ? .38 : .40)!;
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [top, shoulder, body, deep, Color.lerp(deep, body, .55)!],
      stops: full ? const [0, .07, .26, .90, 1] : const [0, .11, .36, .84, 1],
    );
  }
  if (!full) {
    // Airy warm alabaster/cloud-cream pill matching the light concept top rail.
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color.lerp(palette.rail, Colors.white, .72)!,
        palette.rail,
        Color.lerp(palette.rail, palette.hairline, .2)!,
      ],
      stops: const [0, .58, 1],
    );
  }
  // A white nap catches light over the slightly warmer underside.
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color.lerp(palette.composer, palette.pile, .70)!,
      Color.lerp(palette.composer, palette.pile, .37)!,
      Color.lerp(palette.composer, palette.hairline, .28)!,
    ],
    stops: const [0, .42, 1],
  );
}

List<BoxShadow> _winterShadows({
  required bool dark,
  required bool full,
  required WinterHomePalette palette,
}) {
  if (dark) {
    return [
      BoxShadow(
        color: Colors.black.withValues(alpha: full ? .56 : .48),
        blurRadius: full ? 20 : 12,
        spreadRadius: -1,
        offset: Offset(0, full ? 7 : 4),
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: full ? .36 : .34),
        blurRadius: full ? 6 : 4,
        spreadRadius: -1,
        offset: const Offset(0, 2),
      ),
    ];
  }
  if (!full) {
    return [
      BoxShadow(
        color: palette.warmMarker.withValues(alpha: .23),
        blurRadius: 12,
        spreadRadius: -1,
        offset: const Offset(0, 3),
      ),
      BoxShadow(
        color: palette.warmMarker.withValues(alpha: .22),
        blurRadius: 3,
        offset: const Offset(0, 1),
      ),
    ];
  }
  return [
    BoxShadow(
      color: palette.warmMarker.withValues(alpha: .22),
      blurRadius: 16,
      spreadRadius: -1,
      offset: const Offset(0, 5),
    ),
    BoxShadow(
      color: palette.warmMarker.withValues(alpha: .15),
      blurRadius: 4,
      spreadRadius: -1,
      offset: const Offset(0, 1.5),
    ),
  ];
}
