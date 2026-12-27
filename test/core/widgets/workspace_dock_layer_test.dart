import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/widgets/workspace_bottom_bar.dart';
import 'package:towork/core/widgets/workspace_dock_layer.dart';
import 'package:towork/theme/app_theme.dart';

void main() {
  testWidgets('fixed 80px legacy clearance can cover the last scroll item', (
    tester,
  ) async {
    final query = TextEditingController();
    final scroll = ScrollController();
    addTearDown(query.dispose);
    addTearDown(scroll.dispose);
    const last = ValueKey('last-action');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(4)),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              height: 330,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ListView(
                    controller: scroll,
                    padding: const EdgeInsets.only(bottom: 80),
                    children: [
                      const SizedBox(height: 480),
                      SizedBox(
                        height: 56,
                        child: TextButton(
                          key: last,
                          onPressed: () {},
                          child: const Text('Last'),
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: WorkspaceBottomBar(
                      searchController: query,
                      onSearchChanged: (_) {},
                      onClear: query.clear,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final bar = find.byType(WorkspaceBottomBar);
    final barBounds = tester.getRect(bar);
    final lastBounds = tester.getRect(find.byKey(last));
    debugPrint(
      'Search dock height: ${barBounds.height}; overlap: ${lastBounds.bottom - barBounds.top}.',
    );
    expect(barBounds.height, greaterThan(80));
    expect(lastBounds.bottom, greaterThan(barBounds.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'measured dock updates after text size changes and remains actionable',
    (tester) async {
      final query = TextEditingController();
      final scroll = ScrollController();
      addTearDown(query.dispose);
      addTearDown(scroll.dispose);
      const last = ValueKey('last-action');
      var lastTaps = 0;
      double measuredGap() =>
          tester.getRect(find.byType(WorkspaceBottomBar)).top -
          tester.getRect(find.byKey(last)).bottom;

      Future<void> render(double scale, {bool showDock = true}) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 360,
                  height: 330,
                  child: WorkspaceDockLayer(
                    initialDockExtent: 64,
                    dock: showDock
                        ? WorkspaceBottomBar(
                            searchController: query,
                            onSearchChanged: (_) {},
                            onClear: query.clear,
                          )
                        : null,
                    content: (context, clearance) => ListView(
                      controller: scroll,
                      padding: EdgeInsets.only(bottom: clearance),
                      children: [
                        const SizedBox(height: 480),
                        SizedBox(
                          height: 56,
                          child: TextButton(
                            key: last,
                            onPressed: () => lastTaps++,
                            child: const Text('Last'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
      }

      await render(1);
      expect(
        tester.getSize(find.byType(WorkspaceBottomBar)).height,
        lessThanOrEqualTo(72),
      );
      expect(measuredGap(), closeTo(16, .01));

      await render(4);
      expect(
        tester.getSize(find.byType(WorkspaceBottomBar)).height,
        greaterThan(80),
      );
      expect(measuredGap(), closeTo(16, .01));
      await tester.tap(find.byKey(last));
      expect(lastTaps, 1);

      await render(4, showDock: false);
      expect(find.byType(WorkspaceBottomBar), findsNothing);
      expect(scroll.position.maxScrollExtent, closeTo(206, .01));
      expect(tester.takeException(), isNull);
    },
  );
}
