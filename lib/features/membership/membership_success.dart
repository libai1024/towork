import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:towork/l10n/strings.dart';

import '../../app/membership_plan.dart';
import '../../core/membership/membership_mark.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/home_work_mark.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';

/// Local confirmation. A change here never represents a payment receipt.
class MembershipSuccess extends StatefulWidget {
  const MembershipSuccess({super.key, required this.plan});
  final MembershipPlan plan;

  @override
  State<MembershipSuccess> createState() => _MembershipSuccessState();
}

class _MembershipSuccessState extends State<MembershipSuccess> {
  @override
  void initState() {
    super.initState();
    HapticFeedback.lightImpact();
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = context.strings;
    final plan = widget.plan;
    final period = plan.annual ? s.yearlyBuild : s.monthlyBuild2;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: c.bgGround,
          ),
      child: Scaffold(
        key: const ValueKey('membership-success'),
        backgroundColor: c.bgGround,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
                child: Column(
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: IconButton.filled(
                        tooltip: s.dismissSuccessAnimation,
                        style: IconButton.styleFrom(
                          backgroundColor: c.bgPrimary,
                          foregroundColor: c.labelPrimary,
                        ),
                        icon: const Icon(LucideIcons.x, size: 20),
                        onPressed: _close,
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ExcludeSemantics(
                                child: CustomPaint(
                                  painter: _Staff(c.accent),
                                  child: SizedBox(
                                    height: 120,
                                    child: Center(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: c.bgGround,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.all(18),
                                          child: MembershipMark(
                                            key: const ValueKey(
                                              'membership-tier-logo',
                                            ),
                                            plan: plan,
                                            size: 54,
                                            color: c.accentText,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Semantics(
                                header: true,
                                liveRegion: true,
                                child: Text(
                                  s.planChanged,
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.footnote.copyWith(
                                    color: c.labelSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                plan.name,
                                textAlign: TextAlign.center,
                                style: AppTextStyles.display.copyWith(
                                  fontSize: 34,
                                  height: 1.2,
                                  color: c.labelPrimary,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                s.creditsPerMonth(plan.credits),
                                textAlign: TextAlign.center,
                                style: AppTextStyles.body.copyWith(
                                  color: c.labelPrimary,
                                ),
                              ),
                              if (plan.tier >= 2)
                                Text(
                                  '$period  ¥${plan.price}',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.body.copyWith(
                                    color: c.labelPrimary,
                                  ),
                                ),
                              const SizedBox(height: 38),
                              const Center(
                                child: HomeWorkMark(
                                  key: ValueKey('membership-brand-logo'),
                                  width: 24,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Text(
                      s.membershipSessionNotice,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption.copyWith(
                        color: c.labelSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    AppButton(
                      label: s.complete,
                      expand: true,
                      maxLabelLines: null,
                      onPressed: _close,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Five thin pen strokes taper away at the ends of the musical staff.
class _Staff extends CustomPainter {
  const _Staff(this.ink);
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = LinearGradient(
        colors: [
          ink.withValues(alpha: 0),
          ink.withValues(alpha: .65),
          ink.withValues(alpha: .65),
          ink.withValues(alpha: 0),
        ],
      ).createShader(Offset.zero & size);
    for (var i = -2; i <= 2; i++) {
      final line = Path();
      for (var n = 0; n <= 90; n++) {
        final t = n / 90;
        final x = size.width * t;
        final y =
            size.height * .5 + i * 8 + math.sin(t * 2 * math.pi) * (14 + i * 2);
        if (n == 0) {
          line.moveTo(x, y);
        } else {
          line.lineTo(x, y);
        }
      }
      canvas.drawPath(line, brush);
    }
  }

  @override
  bool shouldRepaint(_Staff oldDelegate) => oldDelegate.ink != ink;
}
