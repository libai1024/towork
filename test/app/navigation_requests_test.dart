import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/navigation_requests.dart';

void main() {
  test(
    'cold start preserves callbacks and detaches the same method tear-off',
    () {
      final requests = AppNavigationRequests();
      final events = <String>[];
      requests.go('first', onAccepted: () => events.add('accepted'));
      requests.attach(events.add);
      requests.detach(events.add);
      requests.go('second');
      expect(events, ['accepted', 'first']);
      requests.attach(events.add);
      expect(events, ['accepted', 'first', 'second']);
    },
  );

  for (final approve in [true, false]) {
    test(
      'a pending guard keeps only the newest target, approved=$approve',
      () async {
        final requests = AppNavigationRequests();
        final events = <String>[];
        requests.attach(events.add);
        final decision = Completer<bool>();
        var consulted = 0;
        requests.guard(() => ++consulted == 1 ? decision.future : true);
        requests.go('first', onAccepted: () => events.add('wrong'));
        requests.go('second');
        requests.go('last', onAccepted: () => events.add('accepted'));
        expect(events, isEmpty);
        decision.complete(approve);
        await Future<void>.delayed(Duration.zero);
        expect(events, approve ? ['accepted', 'last'] : isEmpty);
        expect(consulted, approve ? 2 : 1);
      },
    );
  }

  test('a retired window cannot apply a late session change', () async {
    final requests = AppNavigationRequests();
    final events = <String>[];
    final decision = Completer<bool>();
    requests.attach(events.add);
    final unregister = requests.guard(() => decision.future);
    requests.go('old', onAccepted: () => events.add('wrong'));
    requests.detach(events.add);
    unregister();
    final current = <String>[];
    requests.attach(current.add);
    requests.go('current');
    expect(current, ['current']);
    decision.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(events, isEmpty);

    expect(current, ['current']);
  });
}
