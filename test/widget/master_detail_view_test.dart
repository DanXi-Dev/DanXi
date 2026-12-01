import 'package:dan_xi/util/master_detail_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a full-width tab retains the hidden detail route', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(920, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final loggedIn = ValueNotifier(false);
    addTearDown(loggedIn.dispose);
    final navigatorKey = GlobalKey<NavigatorState>();
    const mainPane = Key('main-pane');
    final root = MaterialApp(
      home: PlatformMasterDetailApp(
        navigatorKey: navigatorKey,
        allowDetailPane: loggedIn,
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (context) => switch (settings.name) {
            '/home' => Scaffold(
              body: SizedBox.expand(
                key: mainPane,
                child: Column(
                  children: [
                    TextButton(
                      onPressed: () => smartNavigatorPush(context, '/detail'),
                      child: const Text('Open detail'),
                    ),
                    TextButton(
                      onPressed: () =>
                          PlatformMasterDetailApp.showMainPaneFullWidth(
                            context,
                            true,
                          ),
                      child: const Text('Widen'),
                    ),
                    TextButton(
                      onPressed: () =>
                          PlatformMasterDetailApp.showMainPaneFullWidth(
                            context,
                            false,
                          ),
                      child: const Text('Split'),
                    ),
                  ],
                ),
              ),
            ),
            '/detail' => const Scaffold(body: Text('Detail route')),
            _ => const SizedBox.shrink(),
          },
        ),
      ),
    );

    await tester.pumpWidget(root);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(mainPane)).width, 920);

    loggedIn.value = true;
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(mainPane)).width, 370);
    await tester.tap(find.text('Open detail'));
    await tester.pumpAndSettle();
    expect(find.text('Detail route'), findsOneWidget);

    await tester.tap(find.text('Widen'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(mainPane)).width, 920);
    expect(find.text('Detail route'), findsNothing);

    await tester.tap(find.text('Split'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(mainPane)).width, 370);
    expect(find.text('Detail route'), findsOneWidget);
  });
}
