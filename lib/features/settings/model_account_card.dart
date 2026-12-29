part of 'model_accounts_page.dart';

class _EmptyAccounts extends StatelessWidget {
  const _EmptyAccounts();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Text(
        context.strings.noModelAccountsYet,
        style: AppTextStyles.body.copyWith(color: c.labelSecondary),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    super.key,
    required this.account,
    required this.providerName,
    required this.active,
    required this.priority,
    required this.now,
    required this.refreshing,
    required this.onTap,
    required this.onMenu,
    required this.onRefresh,
  });

  final ModelAccount account;
  final String providerName;
  final bool active;
  final int priority;
  final DateTime now;
  final bool refreshing;
  final VoidCallback onTap;
  final VoidCallback onMenu;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final cooling = account.coolingAt(now);
    final hasQuotaApi = account.descriptor.quota != QuotaSource.none;
    final quota = account.quota?.currentAt(now);
    final windows = quota?.modelWindows.toList() ?? const [];
    final unavailable =
        !account.hasCredential || cooling || quota?.balanceDepleted == true;
    final text = unavailable || account.quota?.hasModelReading == true
        ? accountStatusLabel(account, now)
        : hasQuotaApi
        ? context.strings.quotaNotCheckedYet
        : context.strings.checkProviderConsole;
    final model = account.modelLabel;
    return AppPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      semanticLabel:
          '$providerName / $model'
          '${context.strings.priorityBuild(active ? context.strings.inUseBuild : '', priority, account.descriptor.accessLabel)}'
          '${account.autoRoute ? '' : context.strings.manualOnly}',
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 0, 3, 7),
        decoration: BoxDecoration(
          color: c.bgPrimary,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: active ? c.accent : c.separator, width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                BrandLogo(brand: account.iconFor(), size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        runSpacing: 2,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: ModelIdentityLabel(
                                  provider: providerName,
                                  style: AppTextStyles.footnote.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: c.labelPrimary,
                                  ),
                                ),
                              ),
                              BillingMark(descriptor: account.descriptor),
                            ],
                          ),
                          ModelIdentityLabel(
                            model: model,
                            style: AppTextStyles.caption.copyWith(
                              color: c.labelSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (active)
                  Tooltip(
                    excludeFromSemantics: true,
                    message: context.strings.inUseBuild2,
                    child: Icon(
                      LucideIcons.check,
                      size: 14,
                      color: c.accentText,
                    ),
                  ),
                if (hasQuotaApi && account.hasCredential)
                  _IconAction(
                    icon: LucideIcons.refreshCw,
                    label: context.strings.refreshQuota,
                    accountName: providerName,
                    spinning: refreshing,
                    onTap: refreshing ? null : onRefresh,
                  ),
                _IconAction(
                  icon: LucideIcons.ellipsis,
                  label: context.strings.moreActions,
                  accountName: providerName,
                  onTap: onMenu,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 7),
              child: !unavailable && windows.isNotEmpty
                  ? _remaining(context, windows)
                  : Text(
                      text,
                      style: AppTextStyles.caption.copyWith(
                        color: unavailable ? c.red : c.labelSecondary,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _remaining(BuildContext context, List<QuotaWindow> windows) {
    final title = ExcludeSemantics(
      child: Text(
        context.strings.remainingBuild,
        style: AppTextStyles.caption.copyWith(
          color: AppColors.of(context).labelSecondary,
        ),
      ),
    );
    final meters = CompactQuotaWindows(windows: windows);
    return LayoutBuilder(
      builder: (context, constraints) {
        final caption = AppTextStyles.caption.fontSize!;
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(context).scale(caption) * 18) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, const SizedBox(height: 4), meters],
          );
        }
        return Row(
          children: [
            title,
            const SizedBox(width: 8),
            Expanded(child: meters),
          ],
        );
      },
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.icon,
    required this.label,
    required this.accountName,
    required this.onTap,
    this.spinning = false,
  });
  final IconData icon;
  final String label, accountName;
  final VoidCallback? onTap;
  final bool spinning;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Tooltip(
      excludeFromSemantics: true,
      message: label,
      child: Semantics(
        container: true,
        child: AppPressable(
          onTap: onTap,
          semanticLabel: context.strings.accountActionValue(label, accountName),
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: spinning
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(icon, size: 18, color: c.labelSecondary),
            ),
          ),
        ),
      ),
    );
  }
}
