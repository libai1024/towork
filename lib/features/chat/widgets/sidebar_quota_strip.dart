import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/model_settings_provider.dart';
import '../../../app/routes.dart';
import '../../../app/model_status_clock.dart';
import '../../../core/ai/quota_widgets.dart';
import '../../../core/ai/brand_logos.dart';
import '../../../core/ai/model_identity.dart';
import '../../../core/ai/model_identity_label.dart';
import '../../../core/widgets/app_pressable.dart';
import '../../../core/widgets/plush_edge.dart';
import '../../../theme/winter_home_palette.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';

/// 侧栏额度速览：当前供应商与已返回的额度窗口。
class SidebarQuotaStrip extends ConsumerWidget {
  const SidebarQuotaStrip({super.key, required this.onNavigate});
  final ValueChanged<String> onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(liveModelAccountsProvider);
    final account = accounts?.active;
    final c = AppColors.of(context);
    final reference = PlushEdgeScope.referenceHomeOf(context);
    final background = reference
        ? WinterHomePalette.of(context).modelCard
        : c.fill1;
    if (account == null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(4, reference ? 4 : 0, 4, 8),
        child: AppPressable(
          onTap: () => onNavigate(
            accounts?.accounts.isEmpty == true
                ? AppRoutes.modelAccountNew
                : AppRoutes.modelAccounts,
          ),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.sparkles, size: 16, color: c.accentText),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.strings.addModelAccount,
                    style: AppTextStyles.footnote.copyWith(
                      color: c.labelSecondary,
                    ),
                  ),
                ),
                Icon(
                  LucideIcons.chevronRight,
                  size: 14,
                  color: c.labelTertiary,
                ),
              ],
            ),
          ),
        ),
      );
    }
    final name = accounts!.providerName(account);
    final now = watchModelStatusTime(ref, [account]);
    final status = accountStatusLabel(account, now);
    final attention = accountNeedsAttention(account, now);
    final current = account.quota?.currentAt(now);
    final windows = current?.modelWindows.toList() ?? const [];
    final unavailable =
        !account.hasCredential ||
        account.coolingAt(now) ||
        current?.balanceDepleted == true;
    return Padding(
      padding: EdgeInsets.fromLTRB(4, reference ? 4 : 0, 4, 8),
      child: AppPressable(
        onTap: () => onNavigate(AppRoutes.modelAccounts),
        borderRadius: BorderRadius.circular(14),
        semanticLabel: context.strings.modelsAndUsage(name),
        child: Container(
          padding: EdgeInsets.fromLTRB(
            12,
            reference ? 12 : 10,
            10,
            reference ? 12 : 10,
          ),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(14),
            border: attention
                ? Border.all(color: c.red.withValues(alpha: .35))
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  BrandLogo(brand: account.iconFor(), size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ExcludeSemantics(
                          child: ModelIdentityLabel(
                            provider: name,
                            style: AppTextStyles.footnote.copyWith(
                              color: c.labelPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (windows.isNotEmpty && !unavailable)
                          ExcludeSemantics(
                            child: Text(
                              context.strings.remainingBuild,
                              style: AppTextStyles.caption.copyWith(
                                color: c.labelSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 14,
                    color: c.labelTertiary,
                  ),
                ],
              ),
              if (windows.isEmpty || unavailable) ...[
                const SizedBox(height: 4),
                Text(
                  status,
                  style: AppTextStyles.caption.copyWith(
                    color: attention ? c.red : c.labelSecondary,
                  ),
                ),
              ],
              if (windows.isNotEmpty) ...[
                const SizedBox(height: 6),
                CompactQuotaWindows(windows: windows),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
