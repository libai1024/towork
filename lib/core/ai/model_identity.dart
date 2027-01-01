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

export 'model_account_labels.dart';

// Match only a leading family token. A namespace or private alias alone is
// insufficient evidence, even when its first letters look like a brand.
final _registryPrefix = RegExp(
  r'^(?:(?:global|us|eu|apac|jp|au)\.)?'
  r'(?:anthropic|meta|openai|mistral|deepseek|qwen)\.(?![vr]?[0-9])',
);
final _routerPrefix = RegExp(
  r'^(?:openai|anthropic|google|groq|azure|bedrock|vertex_ai|ollama):(?!latest$)',
);
final _familyPrefix = RegExp(r'^(meta-llama|[a-z]+)(?=$|[0-9._:@ -])');
final _shortSeries = RegExp(r'^(k3|o[134])(?=$|[._:@ -])');
final _stepVersion = RegExp(r'^step[-_ ]?[0-9]');

/// Normalize only for matching. The full ID is used for requests and overrides.
AiBrand brandOfModel(String model) {
  if (model.contains('://')) return AiBrand.compatible;
  var id = model.substring(model.lastIndexOf('/') + 1).trim().toLowerCase();
  id = id.replaceFirst(_routerPrefix, '').replaceFirst(_registryPrefix, '');
  if (id.startsWith('ft:')) id = id.substring(3);
  if (id == '快速') return AiBrand.kimi;
  final series = _shortSeries.firstMatch(id);
  if (series != null) {
    return series[1] == 'k3' ? AiBrand.kimi : AiBrand.openai;
  }
  return switch (_familyPrefix.firstMatch(id)?[1]) {
    'deepseek' => AiBrand.deepseek,
    'glm' || 'zhipu' || 'chatglm' => AiBrand.zhipu,
    'kimi' || 'moonshot' => AiBrand.kimi,
    'claude' => AiBrand.claude,
    'gemini' => AiBrand.gemini,
    'qwen' || 'qwq' => AiBrand.qwen,
    'minimax' => AiBrand.minimax,
    'grok' => AiBrand.grok,
    'mistral' || 'mixtral' || 'codestral' => AiBrand.mistral,
    'llama' || 'meta-llama' => AiBrand.meta,
    'gemma' => AiBrand.gemma,
    'doubao' => AiBrand.doubao,
    'ollama' => AiBrand.ollama,
    'hunyuan' => AiBrand.hunyuan,
    'stepfun' => AiBrand.stepfun,
    'step' when _stepVersion.hasMatch(id) => AiBrand.stepfun,
    'gpt' || 'chatgpt' => AiBrand.openai,
    _ => AiBrand.compatible,
  };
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

String modelIconValue(
  AppLocalizations copy,
  String model,
  Map<String, String> icons,
) {
  final manual = savedBrand(icons[model]);
  final brand = manual ?? brandOfModel(model);
  final name = brand == AiBrand.compatible
      ? copy.genericModelBrand
      : brandLabel(brand);
  return manual == null
      ? copy.automaticModelIconValue(name)
      : copy.manualModelIconValue(name);
}

extension ModelAccountIdentity on ModelAccount {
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
