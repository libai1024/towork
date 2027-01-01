import 'package:flutter/material.dart';

/// Single-line account names keep their ordinal, model IDs keep their suffix.
/// Use the unmodified label for accessibility and every non-visual operation.
class ModelIdentityLabel extends StatelessWidget {
  const ModelIdentityLabel({
    super.key,
    this.provider,
    this.model,
    required this.style,
    this.heading = false,
  }) : assert(provider != null || model != null);

  final String? provider;
  final String? model;
  final TextStyle style;

  /// A sheet header can put each identity on its own line at large scales.
  final bool heading;

  @override
  Widget build(BuildContext context) {
    final full = [?provider, ?model].join(heading ? ' ' : ' / ');
    return LayoutBuilder(
      builder: (context, bounds) {
        final resolved = DefaultTextStyle.of(context).style.merge(style);
        final painter = TextPainter(
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: 1,
        );
        double measure(String value) {
          painter.text = TextSpan(text: value, style: resolved);
          painter.layout();
          return painter.width.ceilToDouble();
        }

        final visible = _fit(bounds.maxWidth, full, measure);
        painter.dispose();
        return Text(
          visible,
          style: style,
          maxLines: heading ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          semanticsLabel: visible == full ? null : full,
        );
      },
    );
  }

  String _fit(double width, String full, double Function(String) measure) {
    if (!width.isFinite || measure(full) <= width) return full;
    final name = provider;
    final id = model;
    String shorten(
      String value,
      double budget, {
      String number = '',
      bool identifier = false,
    }) {
      if (measure(value) <= budget) return value;
      final text = value
          .substring(0, value.length - number.length)
          .characters
          .toList();
      final segment = identifier
          ? value.split(RegExp(r'[-_.:/@]')).last.characters.length
          : 0;
      var start = 0, end = text.length;
      String compose(int length) {
        var tail = length ~/ 2;
        // Prefer a complete variant (e.g. “chat” or “mini”) over a fragment.
        if (identifier && length > 0) {
          tail = (length + 1) ~/ 2;
          if (segment > tail && segment <= length - 2) tail = segment;
        }
        return '${text.take(length - tail).join()}…${text.skip(text.length - tail).join()}$number';
      }

      if (number.isNotEmpty && measure(compose(0)) > budget) {
        return number.trim();
      }
      while (start < end) {
        final middle = (start + end + 1) ~/ 2;
        if (measure(compose(middle)) <= budget) {
          start = middle;
        } else {
          end = middle - 1;
        }
      }
      return compose(start);
    }

    if (name == null) return shorten(id!, width, identifier: true);
    final number = RegExp(r' \(\d+\)$').firstMatch(name)?.group(0) ?? '';
    if (id == null) return shorten(name, width, number: number);
    final leaf = id.split('/').last;
    final route = leaf.isEmpty ? id : leaf;
    if (heading) {
      final title = shorten(name, width, number: number);
      final subtitle = shorten(id, width, identifier: true);
      return '$title\n$subtitle';
    }
    final space = width - measure(' / ');
    final minName = measure('…$number');
    if (space < minName + measure('…${route.characters.take(2)}')) {
      // A tiny one-row composer already has a brand glyph. Keep an
      // account ordinal if present, otherwise show the model variant.
      return number.isEmpty
          ? shorten(route, width, identifier: true)
          : shorten(name, width, number: number);
    }
    final half = (space / 2).floorToDouble();
    final wanted = space - measure(route);
    final nameWidth = (wanted > half ? wanted : half).clamp(minName, space);
    final shortName = shorten(name, nameWidth.toDouble(), number: number);
    final shortModel = shorten(
      route,
      space - measure(shortName),
      identifier: true,
    );
    return '$shortName / $shortModel';
  }
}
