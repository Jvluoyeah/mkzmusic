import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:mikazsukis_playlist/widgets/search_bar_with_suggestions.dart';

void main() {
  late TextEditingController controller;
  late List<String> submitted;
  const result = SearchSuggestResult(
    keywords: ['1 Thing'],
    artists: ['Artist'],
  );
  final field = find.byType(TextField);
  final panel = find.text('搜索建议');

  Future<void> setUpSearch(
    WidgetTester tester, {
    Future<SearchSuggestResult> Function(String)? load,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    controller = TextEditingController();
    addTearDown(controller.dispose);
    submitted = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(
          body: Column(
            children: [
              SearchBarWithSuggestions(
                controller: controller,
                onSubmit: submitted.add,
                loadSuggestions: load ?? (_) async => result,
              ),
              const Spacer(),
              TextButton(
                onPressed: () => submitted.add(controller.text),
                child: const Text('搜索'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.enterText(field, '1');
    await tester.pump();
  }

  Future<void> openPanel(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 210));
    await tester.pumpAndSettle();
    expect(panel, findsOneWidget);
  }

  testWidgets(
    'touch outside dismisses and passes the tap to the search button',
    (tester) async {
      await setUpSearch(tester);
      await openPanel(tester);
      await tester.tap(find.text('搜索'));
      await tester.pumpAndSettle();
      expect(submitted, ['1']);
      expect(panel, findsNothing);
      expect(controller.text, '1');
      await tester.tap(field);
      await openPanel(tester);
      await tester.tapAt(const Offset(20, 550));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
    },
  );

  testWidgets('keyboard search cancels debounce before it can open a popup', (
    tester,
  ) async {
    int count = 0;
    await setUpSearch(
      tester,
      load: (_) async {
        count++;
        return result;
      },
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump(const Duration(seconds: 1));
    expect(count, 0);
    expect(submitted, ['1']);
    expect(panel, findsNothing);
  });

  testWidgets('tapping a suggestion submits it without reopening the overlay', (
    tester,
  ) async {
    await setUpSearch(tester);
    await openPanel(tester);
    await tester.tap(find.text('1 Thing'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(submitted, ['1 Thing']);
    expect(panel, findsNothing);
    expect(controller.text, '1 Thing');
  });

  testWidgets('keyboard search closes an already visible panel', (tester) async {
    await setUpSearch(tester);
    await openPanel(tester);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(submitted, ['1']);
    expect(panel, findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('wide mobile layout keeps the two search fields independent', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(940, 560);
    addTearDown(tester.view.reset);
    final top = TextEditingController();
    final results = TextEditingController();
    addTearDown(top.dispose);
    addTearDown(results.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(
                width: 460,
                child: SearchBarWithSuggestions(
                  controller: top,
                  onSubmit: (text) => results.text = text,
                  loadSuggestions: (_) async => result,
                ),
              ),
              SearchBarWithSuggestions(
                controller: results,
                onSubmit: (_) {},
                loadSuggestions: (_) async => result,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.enterText(field.first, '1');
    await openPanel(tester);
    await tester.tap(find.text('Artist'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(results.text, 'Artist');
    expect(panel, findsNothing);
    await tester.tap(field.last);
    await openPanel(tester);
    await tester.tap(field.first);
    await tester.pump();
    expect(panel, findsNothing);
    await openPanel(tester);
    await tester.dragFrom(const Offset(100, 400), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
  });

  testWidgets('keyboard hide dismisses without relying on a focus change', (
    tester,
  ) async {
    await setUpSearch(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await openPanel(tester);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(controller.text, '1');
  });

  testWidgets(
    'late response after submit cannot replace a new search for the same query',
    (tester) async {
      final pending = Completer<SearchSuggestResult>();
      int count = 0;
      await setUpSearch(
        tester,
        load: (_) => ++count == 1 ? pending.future : Future.value(result),
      );
      await tester.pump(const Duration(milliseconds: 210));
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.tap(field);
      await openPanel(tester);
      pending.complete(const SearchSuggestResult(keywords: ['stale']));
      await tester.pumpAndSettle();
      expect(find.text('stale'), findsNothing);
      expect(find.text('1 Thing'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(controller.text, isEmpty);
    },
  );
}
