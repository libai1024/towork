import 'package:towork/l10n/strings.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/app_preferences_provider.dart';
import '../../../app/chat/chat_model_selection.dart';
import '../../../app/model_settings_provider.dart';
import '../../../app/model_status_clock.dart';
import '../../../app/navigation_requests.dart';
import '../../../app/local_chat_runtime.dart';
import '../../../app/routes.dart';
import '../../../app/workspace_state.dart';
import '../../../domain/ai/model_gateway.dart';
import '../../../domain/settings/app_preferences.dart';
import '../../../domain/settings/model_account_service.dart';
import '../../../domain/settings/model_accounts.dart';
import '../../../domain/settings/model_settings.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/app_switch.dart';
import '../../../core/ai/quota_widgets.dart';
import '../../../core/ai/brand_logos.dart';
import '../../../core/ai/model_identity.dart';
import '../../../core/widgets/app_anchored_popover.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../theme/app_skin_theme.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import 'chat_model_picker_row.dart';

double _menuScale(BuildContext context) {
  if (defaultTargetPlatform != TargetPlatform.iOS) return 1;
  return (MediaQuery.textScalerOf(context).scale(14) / 14)
      .clamp(1.0, 1.6)
      .toDouble();
}

/// Both levels share one anchored surface. Browsing never changes the account.
Future<void> showChatModels(
  BuildContext context,
  WidgetRef ref, {
  GlobalKey? anchorKey,
}) {
  final demo = ref.read(localChatRuntimeProvider) == null;
  return AppAnchoredPopover.show<void>(
    context,
    anchorKey: anchorKey,
    maxWidth: 208 * _menuScale(context),
    scrollContent: false,
    barrierColor: Colors.transparent,
    builder: (_) => _ModelSwitcherPopover(demo: demo),
  );
}

class _ModelSwitcherPopover extends ConsumerStatefulWidget {
  const _ModelSwitcherPopover({required this.demo});
  final bool demo;

  @override
  ConsumerState<_ModelSwitcherPopover> createState() =>
      _ModelSwitcherPopoverState();
}

class _ModelSwitcherPopoverState extends ConsumerState<_ModelSwitcherPopover> {
  ModelAccountService? _service;
  (ProviderKind, String?)? _group;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!widget.demo) _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final service = await ref.read(modelAccountServiceProvider.future);
      if (mounted) setState(() => _service = service);
    } catch (_) {
      if (mounted) {
        setState(() => _error = context.strings.couldntLoadModelSettings);
      }
    }
  }

  Future<void> _save(Future<void> Function() work, {bool close = true}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await work();
      if (mounted && close) AppSheet.finish<void>(context);
    } catch (error) {
      if (mounted) {
        final stale =
            error is SettingsFailure &&
                error.code == SettingsFailureCode.conflict ||
            error is PreferenceFailure &&
                error.code == PreferenceFailureCode.conflict;
        if (stale || error is ModelSelectionRestoreFailure) {
          ref.invalidate(modelAccountsProvider);
          setState(() => _group = null);
        }
        AppToast.show(
          context,
          message: stale
              ? context.strings.modelAccountsChanged
              : error is ModelSelectionRestoreFailure
              ? context.strings.couldntSwitchModelsTurnAutomaticFallbackBack
              : context.strings.couldntSwitchTryAgainLater,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _selectAccount(
    ModelAccountsSnapshot snapshot,
    ModelAccount account,
    String model,
  ) => _save(
    () => selectChatModel(
      accounts: _service!,
      preferences: ref.read(appPreferencesControllerProvider),
      accountId: account.id,
      expected: snapshot,
      model: model,
    ),
  );

  void _openAccountPage(String location) {
    final router = GoRouter.maybeOf(context);
    final requests = ref.read(appNavigationRequestsProvider);
    Navigator.of(context).pop();
    if (router != null) {
      router.push(location);
    } else {
      requests.go(location);
    }
  }

  Widget _divider() => Divider(
    height: 5,
    indent: 6,
    endIndent: 6,
    color: AppColors.of(context).separator,
  );

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.demo ? null : ref.watch(modelAccountsProvider);
    final accounts = snapshot?.valueOrNull;
    final error =
        _error ??
        (snapshot?.hasError == true
            ? context.strings.couldntLoadModelSettings
            : null);
    final ready = widget.demo || (accounts != null && _service != null);
    final c = AppColors.of(context);
    return PopScope<void>(
      canPop: _group == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _group != null) setState(() => _group = null);
      },
      child: TapRegion(
        // Back navigates the two levels. A direct outside tap closes both.
        enabled: _group != null && ModalRoute.isCurrentOf(context) == true,
        consumeOutsideTaps: true,
        onTapOutside: (_) => AppSheet.finish<void>(context),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: 300 * _menuScale(context)),
          child: GlassSurface(
            key: const ValueKey('model-picker'),
            homeSurface: AppSkinTheme.summerOf(context)
                ? HomeSurface.rail
                : null,
            radius: 14,
            padding: const EdgeInsets.all(4),
            child: !ready
                ? SingleChildScrollView(
                    child: SizedBox(
                      height: error == null ? 52 : null,
                      child: Center(
                        heightFactor: 1,
                        child: error == null
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(error, style: AppTextStyles.modelLabel),
                                  TextButton(
                                    onPressed: () {
                                      ref.invalidate(modelAccountsProvider);
                                      ref.invalidate(
                                        modelAccountServiceProvider,
                                      );
                                      _load();
                                    },
                                    child: Text(context.strings.retry),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    key: _group == null
                        ? const PageStorageKey('providers')
                        : ValueKey(_group),
                    primary: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_group == null)
                          ..._providers(accounts)
                        else ...[
                          ChatModelPickerRow(
                            key: const ValueKey('model-picker-back'),
                            label: _groupLabel(_group!, accounts),
                            showFullLabel: _group!.$2 != null,
                            leading: Icon(
                              LucideIcons.chevronLeft,
                              size: 16,
                              color: c.labelPrimary,
                            ),
                            semanticLabel: context.strings.backToProviders,
                            semanticValue: _groupLabel(_group!, accounts),
                            onTap: _saving
                                ? null
                                : () => setState(() => _group = null),
                          ),
                          _divider(),
                          if (widget.demo)
                            ..._demoModels()
                          else
                            ..._models(accounts!),
                        ],
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  // Built-in providers share a submenu. Each compatible endpoint has its own.
  (ProviderKind, String?) _groupOf(ModelAccount account) => (
    account.profile.product,
    account.profile.product == ProviderKind.custom ? account.id : null,
  );

  String _groupLabel(
    (ProviderKind, String?) group,
    ModelAccountsSnapshot? snapshot,
  ) {
    final (product, id) = group;
    if (id == null || snapshot == null) return productLabel(product);
    final account = snapshot.byId(id);
    if (account == null) return productLabel(product);
    return snapshot.providerName(account);
  }

  List<Widget> _providers(ModelAccountsSnapshot? snapshot) {
    final c = AppColors.of(context);
    final autoRoute = ref.watch(
      appPreferencesSnapshotProvider.select((p) => p.autoRoute),
    );
    final groups = widget.demo
        ? {(ProviderKind.moonshot, null)}
        : snapshot!.accounts.map(_groupOf).toSet();
    final active = snapshot?.connectedActive;
    String? iconValue((ProviderKind, String?) group) {
      if (group.$2 == null) return null;
      final custom = snapshot?.byId(group.$2!);
      return custom == null
          ? null
          : modelIconValue(
              context.strings,
              custom.profile.model,
              custom.display.icons,
            );
    }

    return [
      if (!widget.demo && snapshot!.hasCredentials)
        ChatModelPickerRow(
          label: context.strings.automaticFallback,
          leading: Icon(LucideIcons.route, size: 16, color: c.labelPrimary),
          selected: autoRoute,
          onTap: _saving
              ? null
              : () => _save(() async {
                  await ref.read(appPreferencesControllerProvider).save({
                    'auto_route': true,
                  });
                }),
        ),
      for (final group in groups)
        ChatModelPickerRow(
          key: ValueKey(
            group.$2 == null
                ? 'provider-${group.$1.wireId}'
                : 'provider-custom-${group.$2}',
          ),
          label: _groupLabel(group, snapshot),
          semanticValue: iconValue(group),
          showFullLabel: group.$2 != null,
          leading: BrandLogo(
            brand: group.$2 == null
                ? brandOfProduct(group.$1)
                : snapshot!.byId(group.$2!)!.iconFor(),
            size: 16,
          ),
          selected:
              widget.demo ||
              (!autoRoute && active != null && _groupOf(active) == group),
          next: true,
          onTap: _saving ? null : () => setState(() => _group = group),
        ),
      if (!widget.demo) ...[
        if (!snapshot!.hasCredentials)
          ChatModelPickerRow(
            label: context.strings.addModelAccount,
            leading: Icon(LucideIcons.plus, size: 16, color: c.labelPrimary),
            onTap: _saving
                ? null
                : () => _openAccountPage(AppRoutes.modelAccountNew),
          ),
        _divider(),
        ChatModelPickerRow(
          label: context.strings.manageAccounts,
          leading: Icon(
            LucideIcons.settings2,
            size: 16,
            color: c.labelSecondary,
          ),
          onTap: _saving
              ? null
              : () => _openAccountPage(AppRoutes.modelAccounts),
        ),
      ],
    ];
  }

  List<Widget> _models(ModelAccountsSnapshot snapshot) {
    final c = AppColors.of(context);
    final autoRoute = ref.watch(
      appPreferencesSnapshotProvider.select((p) => p.autoRoute),
    );
    final accounts = snapshot.accounts
        .where((a) => _groupOf(a) == _group)
        .toList();
    final active = snapshot.connectedActive;
    final now = watchModelStatusTime(ref, accounts);
    return [
      for (final (index, account) in accounts.indexed) ...[
        if (accounts.length > 1 || accountNeedsAttention(account, now))
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${accounts.length > 1 ? context.strings.account(index + 1) : ''}${accountStatusLabel(account, now)}',
                style: AppTextStyles.caption.copyWith(color: c.labelSecondary),
              ),
            ),
          ),
        if (!account.hasCredential)
          ChatModelPickerRow(
            label: context.strings.addKey,
            leading: Icon(
              LucideIcons.keyRound,
              size: 16,
              color: c.labelPrimary,
            ),
            onTap: _saving
                ? null
                : () => _openAccountPage(AppRoutes.modelAccount(account.id)),
          )
        // Include saved/custom/retired models so existing accounts stay usable.
        else
          for (final model in {
            account.profile.model,
            ...account.descriptor.models.map((preset) => preset.id),
          })
            ChatModelPickerRow(
              key: ValueKey('model-${account.id}-$model'),
              label: account.descriptor.choiceLabel(model),
              showFullLabel: account.profile.product == ProviderKind.custom,
              leading: BrandLogo(brand: account.iconFor(model)),
              semanticValue: account.profile.product == ProviderKind.custom
                  ? modelIconValue(
                      context.strings,
                      model,
                      account.display.icons,
                    )
                  : null,
              semanticLabel: account.profile.product == ProviderKind.custom
                  ? '${snapshot.providerName(account)}，$model'
                  : accounts.length > 1
                  ? '${snapshot.connectionPrefix(account)}，$model'
                  : model,
              selected:
                  !autoRoute &&
                  snapshot.activeId == account.id &&
                  account.profile.model == model,
              onTap: _saving
                  ? null
                  : () => _selectAccount(snapshot, account, model),
            ),
      ],
      if (active != null &&
          _groupOf(active) == _group &&
          active.descriptor.thinkingFor(active.profile.model) !=
              ThinkingControl.none) ...[
        _divider(),
        _thinkingRow(
          !active.profile.disableThinking,
          (value) => _save(() async {
            await _service!.activate(
              active.id,
              disableThinking: !value,
              expected: snapshot,
            );
          }, close: false),
        ),
      ],
      if (accounts.isEmpty)
        ChatModelPickerRow(
          label: context.strings.accountRemovedGoBackAndChooseAnother,
          onTap: () => setState(() => _group = null),
        ),
    ];
  }

  List<Widget> _demoModels() => [
    for (final name in ['K3', context.strings.fast])
      ChatModelPickerRow(
        label: name == 'K3' ? 'Kimi K3' : name,
        leading: const ProviderLogo(ProviderKind.moonshot),
        selected: ref.watch(chatModelProvider) == name,
        onTap: () {
          ref.read(chatModelProvider.notifier).state = name;
          Navigator.of(context).pop();
        },
      ),
    _divider(),
    _thinkingRow(
      ref.watch(chatAdvancedProvider),
      (value) => ref.read(chatAdvancedProvider.notifier).state = value,
    ),
  ];

  Widget _thinkingRow(bool value, ValueChanged<bool> onChanged) => AppSwitchRow(
    padding: const EdgeInsets.only(left: 6),
    label: context.strings.deepThinking,
    style: AppTextStyles.modelLabel,
    value: value,
    onChanged: _saving ? null : onChanged,
  );
}
