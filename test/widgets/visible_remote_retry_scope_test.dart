import 'package:echoes/providers/server_availability_provider.dart';
import 'package:echoes/widgets/visible_remote_retry_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Availability extends ServerAvailabilityNotifier {
  @override
  LibraryAvailability build() =>
      (libraryId: null, status: ServerAvailability.initial);

  void report(ServerAvailability status, String library) {
    state = (libraryId: library, status: status);
  }
}

void main() {
  late ProviderContainer container;
  setUp(() {
    container = ProviderContainer(
      overrides: [serverAvailabilityProvider.overrideWith(_Availability.new)],
    );
  });
  tearDown(() => container.dispose());

  Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: child),
    ),
  );
  void report(ServerAvailability status, {String library = 'home'}) =>
      (container.read(serverAvailabilityProvider.notifier) as _Availability)
          .report(status, library);

  testWidgets('only visible failures retry once on same-library recovery', (
    tester,
  ) async {
    final retried = <String>[];
    Widget scope(String label, {bool failed = true, int branch = 0}) =>
        VisibleRemoteRetryScope(
          debugLabel: label,
          branchIndex: branch,
          shouldRetry: (_) => failed,
          onRetry: (_) => retried.add(label),
          child: const SizedBox(),
        );
    await show(
      tester,
      Column(
        children: [
          scope('failed'),
          scope('healthy', failed: false),
          scope('hidden', branch: 1),
        ],
      ),
    );
    report(ServerAvailability.healthy);
    await tester.pump();
    expect(retried, isEmpty);

    report(ServerAvailability.unreachable);
    report(ServerAvailability.reconnecting);
    await tester.pump();
    expect(retried, isEmpty);
    report(ServerAvailability.healthy);
    await tester.pump();
    report(ServerAvailability.healthy);
    await tester.pump();
    expect(retried, ['failed']);

    report(ServerAvailability.offline);
    await tester.pump();
    report(ServerAvailability.healthy, library: 'office');
    await tester.pump();
    expect(retried, ['failed']);
  });

  testWidgets('a request that returns a failure after recovery retries once', (
    tester,
  ) async {
    final loading = ValueNotifier(true);
    addTearDown(loading.dispose);
    var retries = 0;
    report(ServerAvailability.unreachable);
    await show(
      tester,
      ValueListenableBuilder<bool>(
        valueListenable: loading,
        builder: (_, pending, _) => VisibleRemoteRetryScope(
          debugLabel: 'request',
          isLoading: pending,
          shouldRetry: (_) => !pending,
          onRetry: (_) {
            retries++;
          },
          child: const SizedBox(),
        ),
      ),
    );
    report(ServerAvailability.healthy);
    await tester.pump();
    expect(retries, 0);
    loading.value = false;
    await tester.pump();
    expect(retries, 1);
    await tester.pump();
    expect(retries, 1);
  });
}
