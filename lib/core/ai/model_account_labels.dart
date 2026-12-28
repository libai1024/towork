import '../../domain/ai/model_gateway.dart';
import '../../domain/ai/model_router.dart';
import '../../domain/settings/model_accounts.dart';
import '../../l10n/strings.dart';

String productLabel(ProviderKind product) =>
    localizedBuiltin(ProviderCatalog.of(product).shortLabel);

/// Older accounts persist built-in Chinese labels. Never surface arbitrary
/// provider messages or other unknown text from the cached account row.
String modelPauseReason(String? reason) {
  if (reason != null &&
      ModelFailureCode.values.any(
        (code) => ModelRouter.adviceFor(code)?.reason == reason,
      )) {
    return localizedBuiltin(reason);
  }
  return strings.unavailable;
}

extension ModelPresetLabel on ProviderDescriptor {
  /// An endpoint can accept two IDs marketed under the same display name.
  String choiceLabel(String id) {
    final label = preset(id)?.label;
    if (label == null) return id;
    final duplicate = models.any((p) => p.id != id && p.label == label);
    return duplicate ? '$label ($id)' : label;
  }
}

extension ModelAccountTitle on ModelAccount {
  String get modelLabel => descriptor.choiceLabel(profile.model);
}

/// Name duplicate connections by their position within the namesake group.
/// The account ID, endpoint and credential reference never form part of a label.
extension ModelAccountLabels on ModelAccountsSnapshot {
  String providerName(ModelAccount account) {
    final kind = account.profile.product;
    if (kind != ProviderKind.custom) return productLabel(kind);
    final fallback = productLabel(kind);
    String display(ModelAccount item) =>
        item.display.name.isEmpty ? fallback : item.display.name;
    final name = display(account);
    // Built-in providers share a menu group and keep its localized name.
    // Number only custom connections, including aliases matching that group.
    final reserved = <String>{};
    var builtIn = false;
    var count = 0;
    int? index;
    for (final item in accounts) {
      if (item.profile.product != kind) {
        final product = productLabel(item.profile.product);
        reserved.add(product);
        if (product == name) builtIn = true;
        continue;
      }
      final label = display(item);
      reserved.add(label);
      if (label != name) continue;
      count++;
      if (item.id == account.id) index = count;
    }
    if (index == null || (!builtIn && count < 2)) return name;
    // A user-entered “研发 (1)” keeps its spelling. Number the other
    // “研发” connections in priority order using the remaining labels.
    var number = 0;
    for (var position = 0; position < index; position++) {
      do {
        number++;
      } while (reserved.contains('$name ($number)'));
    }
    return '$name ($number)';
  }

  /// Prefix a built-in model only when its name cannot identify a connection.
  /// Use the same account order as the picker. No endpoint or key is exposed.
  String? connectionPrefix(ModelAccount account) {
    final kind = account.profile.product;
    if (kind == ProviderKind.custom) return providerName(account);
    final group = accounts.where((a) => a.profile.product == kind).toList();
    if (group.length > 1) {
      final index = group.indexWhere((a) => a.id == account.id);
      if (index >= 0) return '${productLabel(kind)} (${index + 1})';
    }
    final id = account.profile.model;
    final name = account.descriptor.preset(id)?.label ?? id;
    final ambiguous = accounts.any(
      (other) =>
          other.profile.product != kind &&
          other.profile.product != ProviderKind.custom &&
          (other.descriptor.preset(other.profile.model)?.label ??
                  other.profile.model) ==
              name,
    );
    return ambiguous ? productLabel(kind) : null;
  }

  String connectionModel(ModelAccount account, {bool compact = false}) {
    final profile = account.profile;
    final model =
        compact &&
            profile.product != ProviderKind.custom &&
            account.descriptor.preset(profile.model) == null
        ? ProviderCatalog.modelLabel(profile.model, kind: profile.product)
        : account.modelLabel;
    final prefix = connectionPrefix(account);
    return prefix == null ? model : '$prefix / $model';
  }
}
