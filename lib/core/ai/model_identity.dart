import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../widgets/app_pressable.dart';
import '../../domain/ai/model_gateway.dart';
import '../../domain/settings/model_accounts.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_radii.dart';
import '../../theme/app_text_styles.dart';
import 'brand_logos.dart';

/// Normalize only for matching. The full ID is used for requests and overrides.
AiBrand brandOfModel(String model) {
  model = model.trim().split('/').last.toLowerCase();
  if (model.startsWith('deepseek')) return AiBrand.deepseek;
  if (model.startsWith('glm') ||
      model.startsWith('zhipu') ||
      model.startsWith('chatglm')) {
    return AiBrand.zhipu;
  }
  if (model.startsWith('kimi') ||
      model.startsWith('moonshot') ||
      RegExp(r'^k3(?:[.-]|$)').hasMatch(model) ||
      model == '快速') {
    return AiBrand.kimi;
  }
  if (model.startsWith('claude')) return AiBrand.claude;
  if (model.startsWith('gemini')) return AiBrand.gemini;
  if (model.startsWith('qwen') || model.startsWith('qwq')) return AiBrand.qwen;
  if (model.startsWith('minimax')) return AiBrand.minimax;
  if (model.startsWith('grok')) return AiBrand.grok;
  if (model.startsWith('mistral') ||
      model.startsWith('mixtral') ||
      model.startsWith('codestral')) {
    return AiBrand.mistral;
  }
  if (model.startsWith('llama') || model.startsWith('meta-llama')) {
    return AiBrand.meta;
  }
  if (model.startsWith('gemma')) return AiBrand.gemma;
  if (model.startsWith('doubao')) return AiBrand.doubao;
  if (model.startsWith('ollama')) return AiBrand.ollama;
  if (model.startsWith('hunyuan')) return AiBrand.hunyuan;
  if (model.startsWith('step-') || model.startsWith('stepfun')) {
    return AiBrand.stepfun;
  }
  if (model.startsWith('gpt-') ||
      model.startsWith('chatgpt-') ||
      RegExp(r'^o[134](?:-|$)').hasMatch(model)) {
    return AiBrand.openai;
  }
  return AiBrand.compatible;
}

AiBrand? savedBrand(String? id) =>
    AiBrand.values.where((brand) => brand.name == id).firstOrNull;

AiBrand modelBrand(
  ProviderKind product,
  String model,
  Map<String, String> icons,
) => product == ProviderKind.custom
    ? savedBrand(icons[model]) ?? brandOfModel(model)
    : brandOfProduct(product);

extension ModelAccountIdentity on ModelAccount {
  String get providerLabel =>
      profile.product == ProviderKind.custom && display.name.isNotEmpty
      ? display.name
      : productLabel(profile.product);

  AiBrand iconFor([String? model]) =>
      modelBrand(profile.product, model ?? profile.model, display.icons);
}

AiBrand brandOfProduct(ProviderKind product) => switch (product) {
  ProviderKind.moonshot || ProviderKind.kimiCode => AiBrand.kimi,
  ProviderKind.deepseek => AiBrand.deepseek,
  ProviderKind.zhipu || ProviderKind.zhipuCoding => AiBrand.zhipu,
  ProviderKind.custom => AiBrand.compatible,
};

class ProviderLogo extends StatelessWidget {
  const ProviderLogo(this.product, {super.key, this.size = 16});
  final ProviderKind product;
  final double size;

  @override
  Widget build(BuildContext context) =>
      BrandLogo(brand: brandOfProduct(product), size: size);
}

/// 各服务商的模型清单，出自服务商目录（连接页建议与对话页模型切换共用）。
List<String> modelsForProduct(ProviderKind product) => [
  for (final preset in ProviderCatalog.of(product).models) preset.id,
];

/// 服务商显示名（对话页模型切换头部与额度页「模型服务」行共用）。
String productLabel(ProviderKind product) =>
    localizedBuiltin(ProviderCatalog.of(product).shortLabel);

String shortModelLabel(String model) => ProviderCatalog.modelLabel(model);

/// AI 生成标记：品牌 logo + 短名，用于区分不同模型产生的记录。
/// [model] 为空（历史数据/演示）时回退通用 AI 图标。
class ModelSourceBadge extends StatelessWidget {
  const ModelSourceBadge({super.key, this.model, this.product, this.onTap});
  final ProviderKind? product;
  final String? model;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final known = model != null && model!.isNotEmpty;
    // Historical records identify a provider, without an account to resolve.
    final brand = product != null
        ? brandOfProduct(product!)
        : known
        ? brandOfModel(model!)
        : null;
    final label = known ? shortModelLabel(model!) : 'AI';
    final content = Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(color: c.fill1, borderRadius: AppRadii.brFull),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (brand != null)
            BrandLogo(brand: brand, size: 12)
          else
            Icon(LucideIcons.sparkles, size: 12, color: c.labelSecondary),
          const SizedBox(width: 4),
          // 窄列表里徽章可被压缩：标签省略而不撑破行。
          Flexible(
            child: Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: c.labelSecondary,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return Tooltip(
      message: known
          ? context.strings.viewChatGeneratedBy(label)
          : context.strings.viewSourceChat,
      child: AppPressable(
        onTap: onTap,
        semanticLabel: context.strings.viewTaskSourceChat,
        child: SizedBox(width: 44, height: 44, child: Center(child: content)),
      ),
    );
  }
}

/// 图标 + 模型名（模型切换按钮/列表行用），不含底色。
class ModelIdentityRow extends StatelessWidget {
  const ModelIdentityRow({super.key, required this.model, this.dimmed = false});
  final String model;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final color = dimmed ? c.labelTertiary : c.labelPrimary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BrandLogo(brand: brandOfModel(model), size: 14),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            shortModelLabel(model),
            style: AppTextStyles.menuLabel.copyWith(color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
