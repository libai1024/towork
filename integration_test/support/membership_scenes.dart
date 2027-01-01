import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:towork/app/membership_plan.dart';
import 'package:towork/app/routes.dart';

/// In-session plan selection in the isolated audit app. No payment APIs.
Future<void> captureMembershipScenes(
  WidgetTester tester,
  ProviderContainer container,
  GoRouter router,
  Future<void> Function(String) capture,
) async {
  for (final level in ['Free', 'Beta', 'Max', 'Pro']) {
    final item = find.byKey(ValueKey('membership-level-$level'));
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pumpAndSettle();
    await capture('membership-${level.toLowerCase()}');
  }
  final yearly = find.byKey(const ValueKey('membership-yearly'));
  await tester.ensureVisible(yearly);
  await tester.tap(yearly);
  await tester.pumpAndSettle();
  expect(container.read(membershipSelectionProvider), isNull);
  await capture('membership-yearly');
  await tester.tap(find.byKey(const ValueKey('membership-apply')));
  await tester.pumpAndSettle();
  final applied = container.read(membershipSelectionProvider)!;
  expect(applied.annual, isTrue);
  expect(applied.price, 380);
  await capture('membership-success');
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  router.go(AppRoutes.membership);
  await tester.pumpAndSettle();
  await capture('membership-current');
  container.read(membershipSelectionProvider.notifier).state = null;
}
