import 'dart:convert';
import 'dart:ui' as ui;

import 'package:dan_xi/generated/l10n.dart';
import 'package:dan_xi/model/forum/jwt.dart';
import 'package:dan_xi/page/forum/hole_editor.dart';
import 'package:dan_xi/platform/harmony/harmony_controls.dart';
import 'package:dan_xi/platform/harmony/harmony_menu.dart';
import 'package:dan_xi/platform/harmony/harmony_native_view.dart';
import 'package:dan_xi/platform/harmony/harmony_platform.dart';
import 'package:dan_xi/platform/harmony/harmony_scroll.dart';
import 'package:dan_xi/provider/forum_provider.dart';
import 'package:dan_xi/provider/settings_provider.dart';
import 'package:dan_xi/repository/forum/forum_repository.dart';
import 'package:dan_xi/util/forum/editor_object.dart';
import 'package:dan_xi/util/shared_preferences.dart';
import 'package:dan_xi/widget/forum/ottag_selector.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const channel = MethodChannel('com.fduhole.danxi/windowChrome');

  testWidgets('bar material blurs the live page and fades within both bars', (
    tester,
  ) async {
    final boundary = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(scaffoldBackgroundColor: Colors.white),
        home: Center(
          child: RepaintBoundary(
            key: boundary,
            child: const SizedBox.square(
              dimension: 160,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: ColoredBox(color: Colors.black)),
                        Expanded(child: ColoredBox(color: Colors.white)),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0, right: 0, top: 0, height: 56,
                    child: HarmonyBarBackdrop(),
                  ),
                  Positioned(
                    left: 0, right: 0, bottom: 0, height: 56,
                    child: HarmonyBarBackdrop(atTop: false),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNWidgets(2));
    final renderBox = boundary.currentContext!.findRenderObject()!
        as RenderRepaintBoundary;
    final pixels = (await tester.runAsync(() async {
      final image = await renderBox.toImage();
      try {
        return image.toByteData(format: ui.ImageByteFormat.rawRgba);
      } finally {
        image.dispose();
      }
    }))!;
    int red(int x, int y) => pixels.getUint8((160 * y + x) * 4);
    expect(red(78, 20) - red(15, 20), greaterThan(12));
    expect(red(78, 139) - red(15, 139), greaterThan(12));
    expect(red(78, 55), lessThan(10));
    expect(red(78, 104), lessThan(10));
    expect(red(78, 80), 0);
  });

  testWidgets('covering a system control paints the local fallback behind the dialog', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final layouts = <List<dynamic>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'available') return true;
      if (call.method == 'layout')
        layouts.add(jsonDecode(call.arguments as String) as List<dynamic>);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 280,
              height: 56,
              child: HarmonyView(
                type: 'tabs',
                configuration: '{"selected":0}',
                fallback: const Text('tabs fallback'),
                onAction: (_, _) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final slot = layouts.last.single as Map<String, dynamic>;
    expect(find.text('tabs fallback'), findsNothing);
    final dialog = showDialog<void>(
      context: navigator.currentState!.overlay!.context,
      builder: (_) => const Dialog(child: Text('options')),
    );
    await tester.pumpAndSettle();
    expect(layouts.last, isEmpty);
    expect(find.text('tabs fallback'), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    await dialog;
    expect(layouts.last.single['id'], slot['id']);
    expect(find.text('tabs fallback'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('post tags can be selected above the draft with the keyboard open', (
    tester,
  ) async {
    HarmonyPlatform.debugOverrideSupported = true;
    addTearDown(() => HarmonyPlatform.debugOverrideSupported = null);
    SharedPreferences.setMockInitialValues({});
    XSharedPreferences.resetForTesting();
    const storage = MethodChannel('com.fduhole.danxi/platform');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      storage,
      (call) async => call.method == 'readSecret' ? '0123456789abcdef' : null,
    );
    final settings = SettingsProvider.getInstance()
      ..preferences = (await tester.runAsync(XSharedPreferences.getInstance))!;
    addTearDown(() {
      messenger.setMockMethodCallHandler(storage, null);
      settings.preferences = null;
      XSharedPreferences.resetForTesting();
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    tester.view.viewInsets = const FakeViewPadding(bottom: 350);
    addTearDown(tester.view.reset);
    final draft = EditorObject(0, EditorObjectType.NEW_POST);
    final forum = ForumProvider()
      ..token = JWToken('mock-token', 'mock-refresh');
    ForumProvider.init(forum);
    addTearDown(forum.dispose);
    // ignore: invalid_use_of_protected_member
    final transport = ForumRepository.getInstance().dio;
    final tags = InterceptorsWrapper(
      onRequest: (request, handler) => handler.resolve(
        Response(
          requestOptions: request,
          statusCode: 200,
          data: [{'tag_id': 1, 'temperature': 2, 'name': 'Study'}],
        ),
      ),
    );
    transport.interceptors.insert(0, tags);
    addTearDown(() => transport.interceptors.remove(tags));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: forum,
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          home: BBSEditorPage(
            arguments: {'object': draft, 'placeholder': 'Draft text', 'tags': true},
          ),
        ),
      ),
    );
    await tester.pump();

    final selector = find.descendant(
      of: find.byType(OTTagSelector),
      matching: find.byType(TextField),
    );
    final body = find.descendant(
      of: find.byType(HarmonyWritingField),
      matching: find.byType(TextField),
    );
    expect(tester.getRect(selector).bottom, lessThan(tester.getTopLeft(body).dy));
    expect(tester.getRect(selector).bottom, lessThan(450));
    final draftInput = find.descendant(
      of: body,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(draftInput).focusNode.hasFocus, isTrue);
    await tester.tap(selector);
    await tester.pump();
    final tagInput = find.descendant(
      of: selector,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(tagInput).focusNode.hasFocus, isTrue);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Study').hitTestable());
    await tester.pumpAndSettle();
    expect(forum.editorCache[draft]!.tags.single.name, 'Study');
    expect(tester.widget<TextField>(body).controller!.text, 'Draft text');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an anchored choice preserves checked state, cancellation and its original action', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final requests = <Map<String, dynamic>>[];
    int? nextAnswer;
    final choices = <String?>[];
    var opens = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      requests.add(jsonDecode(call.arguments as String) as Map<String, dynamic>);
      return nextAnswer;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              child: const Text('Sort'),
              onPressed: () async {
                choices.add(
                  await showHarmonyMenu(context, [
                    const HarmonyMenuItem('recent', 'Recent', checked: true),
                    HarmonyMenuItem('created', 'Created', onTap: () => opens++),
                  ], anchor: 'sort-button'),
                );
              },
            ),
          ),
        ),
      ),
    );
    for (final answer in [null, 1]) {
      nextAnswer = answer;
      await tester.tap(find.text('Sort'));
      await tester.pumpAndSettle();
    }
    expect(requests.first['anchor'], 'sort-button');
    expect(requests.first['choices'][0]['checked'], true);
    expect(choices, [null, 'created']);
    expect(opens, 1);
  });

  testWidgets('the editor keeps the draft while switching between writing and preview', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HarmonyComposeArea(
            editLabel: 'Write',
            previewLabel: 'Preview',
            field: HarmonyWritingField(controller: controller, hint: 'Body'),
            tools: const Text('Tools'),
            preview: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (_, value, _) => Text(value.text),
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Course review');
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.text('Course review'), findsOneWidget);
    await tester.tap(find.text('Write'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Course review');
  });
}
