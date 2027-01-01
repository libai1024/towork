import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../app/workspace_clock.dart';
import '../../../l10n/strings.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import '../../../core/widgets/home_work_mark.dart';

enum _DayPart {
  morning,
  afternoon,
  evening,
  night;

  static _DayPart at(DateTime now) => switch (now.toLocal().hour) {
    < 5 => night,
    < 12 => morning,
    < 18 => afternoon,
    _ => evening,
  };
}

/// A single short welcome for the empty conversation on both mobile and
/// desktop. Only named profiles depend on the time of day.
class ChatHomeWelcome extends ConsumerWidget {
  const ChatHomeWelcome({super.key, this.desktop = false});
  final bool desktop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider);
    final name = profile.nickname.trim();
    final copy = context.strings;
    final String greeting;
    if (profile.hasDefaultNickname || name.isEmpty) {
      greeting = copy.homePrompt;
    } else {
      final part = ref.watch(
        workspaceClockProvider.select((time) => _DayPart.at(time.now)),
      );
      greeting = switch (part) {
        _DayPart.morning => copy.homeMorning(name),
        _DayPart.afternoon => copy.homeAfternoon(name),
        _DayPart.evening => copy.homeEvening(name),
        _DayPart.night => copy.homeHello(name),
      };
    }
    final style = AppTextStyles.homeGreeting.copyWith(
      fontSize: desktop
          ? 30
          : MediaQuery.sizeOf(context).width >= 360
          ? 28
          : null,
      color: AppColors.of(context).labelPrimary,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final scaled = scaler.scale(style.fontSize!);
    final mark = HomeWorkMark(width: (scaled * 1.32).clamp(28.0, 48.0));
    return Semantics(
      header: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final measured = MediaQuery.boldTextOf(context)
              ? style.copyWith(fontWeight: FontWeight.bold)
              : style;
          final painter = TextPainter(
            text: TextSpan(text: greeting, style: measured),
            textDirection: Directionality.of(context),
            textScaler: scaler,
            locale: Localizations.localeOf(context),
            maxLines: 1,
          )..layout(maxWidth: box.maxWidth);
          final wraps = painter.didExceedMaxLines;
          painter.dispose();
          final visible =
              wraps && !profile.hasDefaultNickname && name.isNotEmpty
              ? _breakAtName(greeting, name)
              : greeting;
          final text = Text(
            visible,
            key: const ValueKey('home-greeting'),
            semanticsLabel: greeting,
            textAlign: TextAlign.center,
            textWidthBasis: TextWidthBasis.longestLine,
            style: style,
          );
          if (!desktop || wraps) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [mark, const SizedBox(height: 10), text],
            );
          }
          return Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 14,
            runSpacing: 10,
            children: [mark, text],
          );
        },
      ),
    );
  }

  // Split between salutation and name, never at a comma inside the nickname.
  // The Japanese honorific stays with the name. The spoken label stays whole.
  static String _breakAtName(String greeting, String name) {
    if (greeting.endsWith(name)) {
      final before = greeting.substring(0, greeting.length - name.length);
      final salutation = before.replaceFirst(RegExp(r'[,，]\s*$'), '');
      if (salutation.isNotEmpty && salutation != before) {
        return '$salutation\n$name';
      }
    }
    if (greeting.startsWith(name)) {
      final divider = greeting.indexOf('、', name.length);
      if (divider >= 0) {
        return '${greeting.substring(0, divider)}\n${greeting.substring(divider + 1)}';
      }
    }
    return greeting;
  }
}
