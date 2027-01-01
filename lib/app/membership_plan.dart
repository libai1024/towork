import 'package:intl/intl.dart';
import 'package:towork/l10n/strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Presentation-only subscription state. Never consumed by AI quotas or billing.
enum MembershipFamily {
  music('乐章'),
  alpine('山岳');

  const MembershipFamily(this._label);
  final String _label;
  String get label => localizedBuiltin(_label);

  String englishName(int tier) => switch (this) {
    music => ['Note', 'Prelude', 'Sonata', 'Symphony'][tier],
    alpine => ['Vale', 'Ridge', 'Summit', 'Zenith'][tier],
  };
  String title(int tier) => switch (this) {
    music => [
      strings.note,
      strings.overture,
      strings.sonata,
      strings.symphony,
    ][tier],
    alpine => [
      strings.valley,
      strings.ridge,
      strings.summit,
      strings.zenith,
    ][tier],
  };
  String asset(int tier, String extension) =>
      'assets/membership/${englishName(tier).toLowerCase()}.$extension';
}

const membershipCreditAmounts = [100, 500, 3000, 10000];
final membershipCredits = List<String>.unmodifiable(
  membershipCreditAmounts.map(NumberFormat.decimalPattern('en_US').format),
);
const membershipLevels = ['Free', 'Beta', 'Pro', 'Max'];

int membershipTierForLabel(String label) {
  final value = label.toLowerCase();
  for (var i = 3; i > 0; i--) {
    if (value.contains(membershipLevels[i].toLowerCase()) ||
        MembershipFamily.values.any(
          (family) =>
              value.contains(family.title(i)) ||
              value.contains(family.englishName(i).toLowerCase()),
        )) {
      return i;
    }
  }
  return 0;
}

class MembershipPlan {
  const MembershipPlan({
    required this.family,
    required this.tier,
    this.annual = false,
  });
  final MembershipFamily family;
  final int tier;
  final bool annual;
  String get title => family.title(tier);
  String get name => family.englishName(tier);
  String get credits => membershipCredits[tier];
  int get price => switch (tier) {
    2 => annual ? 380 : 38,
    3 => annual ? 980 : 98,
    _ => 0,
  };
  String get period => annual ? strings.year : strings.month;
}

// Deliberately scoped to the running app. No production identity is overwritten.
final membershipSelectionProvider = StateProvider<MembershipPlan?>(
  (ref) => null,
);
