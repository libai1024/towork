part of 'heatmap_card.dart';

Color _levelColor(AppColors c, int level) => switch (level) {
  0 => c.fill1,
  1 => c.brand.withValues(alpha: 0.2),
  2 => c.brand.withValues(alpha: 0.4),
  3 => c.brand.withValues(alpha: 0.65),
  _ => c.brand,
};

class _HeatmapGrid extends StatefulWidget {
  const _HeatmapGrid({required this.window, required this.onSelect});

  final HeatmapWindow window;
  final ValueChanged<DateTime> onSelect;

  @override
  State<_HeatmapGrid> createState() => _HeatmapGridState();
}

class _HeatmapGridState extends State<_HeatmapGrid>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  DateTime? _selected;
  late final AnimationController _pulse =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 160),
        reverseDuration: AppMotion.exit,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _pulse.reverse();
      });

  @override
  void didUpdateWidget(_HeatmapGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.window.metric != widget.window.metric) _selected = null;
  }

  @override
  void dispose() {
    _pulse.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onTap(TapUpDetails details, _HeatmapGeometry layout) {
    final index = layout.indexAt(details.localPosition);
    if (index == null) return;
    final date = widget.window.dates[index];
    if (date.isAfter(widget.window.today)) return;
    HapticFeedback.lightImpact();
    setState(() => _selected = date);
    if (!MediaQuery.disableAnimationsOf(context)) _pulse.forward(from: 0);
    widget.onSelect(date);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final words = context.strings;
    final style = AppTextStyles.caption.copyWith(color: colors.labelSecondary);
    final labels = [words.mon, words.wed, words.fri, words.weekdaySunday];
    final scaler = MediaQuery.textScalerOf(context);
    final measure = TextPainter(
      text: TextSpan(text: labels.join(), style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final layout = _HeatmapGeometry(measure.height);
    measure.dispose();
    final months = DateFormat.MMM(Localizations.localeOf(context).toString());

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: layout.header, right: 6),
          child: SizedBox(
            height: layout.height - layout.header,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [for (final text in labels) Text(text, style: style)],
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final fullColumns = (box.maxWidth / layout.pitch).floor();
              final width = math.min(layout.width, fullColumns * layout.pitch);
              return Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: width,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    // Keep the newest week in view on first paint and when resizing.
                    reverse: true,
                    primary: false,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTapUp: (details) => _onTap(details, layout),
                      child: RepaintBoundary(
                        child: CustomPaint(
                          size: Size(layout.width, layout.height),
                          painter: _HeatmapPainter(
                            colors: colors,
                            window: widget.window,
                            layout: layout,
                            style: style,
                            scaler: scaler,
                            months: months,
                            viewportWidth: width,
                            scroll: _scroll,
                            selected: _selected,
                            pulse: _pulse,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Row labels and cells share centers, even when system text is enlarged.
class _HeatmapGeometry {
  _HeatmapGeometry(this.labelHeight)
    : pitch = math.max(12, labelHeight / 2 + 2);

  final double pitch;
  final double labelHeight;
  double get header => labelHeight + 3;
  double get width => HeatmapWindow.weeks * pitch;
  double get height => header + labelHeight + 6 * pitch;
  double get top => header + (labelHeight - pitch) / 2;

  int? indexAt(Offset point) {
    final col = (point.dx / pitch).floor();
    final row = ((point.dy - top) / pitch).floor();
    if (col < 0 || col >= HeatmapWindow.weeks || row < 0 || row >= 7) {
      return null;
    }
    return col * 7 + row;
  }

  Rect cell(int col, int row) => Rect.fromLTWH(
    col * pitch + 1,
    top + row * pitch + 1,
    pitch - 2,
    pitch - 2,
  );
}

class _HeatmapPainter extends CustomPainter {
  _HeatmapPainter({
    required this.colors,
    required this.window,
    required this.layout,
    required this.style,
    required this.scaler,
    required this.months,
    required this.viewportWidth,
    required this.scroll,
    required this.selected,
    required this.pulse,
  }) : super(repaint: Listenable.merge([scroll, pulse]));

  final AppColors colors;
  final HeatmapWindow window;
  final _HeatmapGeometry layout;
  final TextStyle style;
  final TextScaler scaler;
  final DateFormat months;
  final double viewportWidth;
  final ScrollController scroll;
  final DateTime? selected;
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final left =
        math.max(0.0, size.width - viewportWidth) -
        (scroll.hasClients ? scroll.offset : 0.0);
    final right = left + viewportWidth;
    _paintMonths(canvas, left, right);
    final fill = Paint();
    final first = math.max(0, (left / layout.pitch).floor());
    final end = math.min(HeatmapWindow.weeks, (right / layout.pitch).ceil());
    const radius = Radius.circular(AppRadii.xs);
    for (var col = first; col < end; col++) {
      for (var row = 0; row < 7; row++) {
        final date = window.dates[col * 7 + row];
        final count = window.activity[date] ?? 0;
        fill.color = date.isAfter(window.today)
            ? colors.fill1.withValues(alpha: 0.5)
            : _levelColor(colors, heatLevel(count, window.metric));
        var rect = layout.cell(col, row);
        if (date == selected) {
          rect = rect.inflate(
            rect.width * 0.075 * Curves.easeOut.transform(pulse.value),
          );
        }
        final cell = RRect.fromRectAndRadius(rect, radius);
        canvas.drawRRect(cell, fill);
        if (date == selected) {
          canvas.drawRRect(
            cell,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = colors.labelPrimary,
          );
        }
      }
    }
  }

  // Place the newest visible month first. Even one week of the new month
  // gets a full label. Older months leave room for it as the grid scrolls.
  void _paintMonths(Canvas canvas, double left, double right) {
    DateTime monthOf(int week) =>
        week == HeatmapWindow.weeks - 1 ? window.today : window.dates[week * 7];
    final start = math.max(left, 0.0);
    var limit = math.min(right, layout.width);
    var col = (limit / layout.pitch).ceil() - 1;
    while (col >= 0 && (col + 1) * layout.pitch > start && limit > start) {
      final month = monthOf(col);
      while (col > 0 && monthOf(col - 1).month == month.month) {
        col--;
      }
      final label = TextPainter(
        text: TextSpan(text: months.format(month), style: style),
        textScaler: scaler,
        textDirection: TextDirection.ltr,
      )..layout();
      final origin = col * layout.pitch;
      final x = math.min(math.max(start, origin + 1), limit - label.width);
      if (x >= start && x + label.width > origin) {
        label.paint(canvas, Offset(x, 0));
        limit = x - 6;
      }
      label.dispose();
      col--;
    }
  }

  @override
  bool shouldRepaint(_HeatmapPainter old) =>
      old.window != window ||
      old.selected != selected ||
      old.viewportWidth != viewportWidth ||
      old.colors != colors ||
      old.style != style ||
      old.scaler != scaler ||
      old.months.locale != months.locale;
}
