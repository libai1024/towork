import '../../domain/ai/model_gateway.dart';
import '../../domain/settings/model_accounts.dart';
import '../../l10n/strings.dart';

String productLabel(ProviderKind product) =>
    localizedBuiltin(ProviderCatalog.of(product).shortLabel);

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
    var count = 0;
    int? index;
    for (final item in accounts) {
      if (item.profile.product != kind || display(item) != name) continue;
      count++;
      if (item.id == account.id) index = count;
    }
    return count > 1 && index != null ? '$name ($index)' : name;
  }

  String connectionModel(ModelAccount account, {bool compact = false}) {
    final profile = account.profile;
    final model = compact
        ? ProviderCatalog.modelLabel(profile.model, kind: profile.product)
        : account.descriptor.preset(profile.model)?.label ?? profile.model;
    return profile.product == ProviderKind.custom
        ? '${providerName(account)} / $model'
        : model;
  }
}
