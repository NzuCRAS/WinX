import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:xdnmb_client/src/app/settings_controller.dart';
import 'package:xdnmb_client/src/data/app_settings.dart';
import 'package:xdnmb_client/src/data/cookie_store.dart';
import 'package:xdnmb_client/src/data/history_store.dart';
import 'package:xdnmb_client/src/data/local_prefs.dart';
import 'package:xdnmb_client/src/ui/pages/settings/shortcut_settings_page.dart';
import 'package:xdnmb_client/src/ui/widgets/composer_panel.dart';
import 'package:xdnmb_client/src/ui/widgets/post_content.dart';
import 'package:xdnmb_client/src/ui/widgets/smooth_scroll.dart';

void main() {
  group('AppSettings.copyWith', () {
    test('clears nullable fields when explicitly passed null', () {
      final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final initial = AppSettings(
        databaseDirectory: r'C:\db',
        downloadDirectory: r'C:\dl',
        sidebarWidth: 280,
        threadLeftMargin: 40,
        lastUpdateCheckAt: now,
      );

      final cleared = initial.copyWith(
        databaseDirectory: null,
        downloadDirectory: null,
        sidebarWidth: null,
        threadLeftMargin: null,
        lastUpdateCheckAt: null,
      );

      expect(cleared.databaseDirectory, isNull);
      expect(cleared.downloadDirectory, isNull);
      expect(cleared.sidebarWidth, isNull);
      expect(cleared.threadLeftMargin, isNull);
      expect(cleared.lastUpdateCheckAt, isNull);

      final roundTripped = AppSettings.fromJsonString(cleared.toJsonString());
      expect(roundTripped.databaseDirectory, isNull);
      expect(roundTripped.downloadDirectory, isNull);
      expect(roundTripped.sidebarWidth, isNull);
      expect(roundTripped.threadLeftMargin, isNull);
      expect(roundTripped.lastUpdateCheckAt, isNull);
    });

    test('preserves nullable fields when omitted', () {
      final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final initial = AppSettings(
        databaseDirectory: r'C:\db',
        downloadDirectory: r'C:\dl',
        sidebarWidth: 280,
        threadLeftMargin: 40,
        lastUpdateCheckAt: now,
      );

      final updated = initial.copyWith(previewMaxLines: 12);

      expect(updated.previewMaxLines, 12);
      expect(updated.databaseDirectory, r'C:\db');
      expect(updated.downloadDirectory, r'C:\dl');
      expect(updated.sidebarWidth, 280);
      expect(updated.threadLeftMargin, 40);
      expect(updated.lastUpdateCheckAt, now);
    });
  });

  group('HistoryEntry.fromJson', () {
    test('returns null when visitedAt is missing or invalid', () {
      expect(HistoryEntry.fromJson({'threadId': 123}), isNull);
      expect(
        HistoryEntry.fromJson({'threadId': 123, 'visitedAt': 'not-a-date'}),
        isNull,
      );
      expect(
        HistoryEntry.fromJson({'threadId': 123, 'visitedAt': ''}),
        isNull,
      );
    });

    test('parses valid entry accurately', () {
      final entry = HistoryEntry.fromJson({
        'threadId': 456,
        'title': 'test',
        'visitedAt': '2026-04-20T12:34:56.000Z',
      });
      expect(entry, isNotNull);
      expect(entry!.threadId, 456);
      expect(entry.title, 'test');
      expect(entry.visitedAt.toUtc().toIso8601String(),
          '2026-04-20T12:34:56.000Z');
    });
  });

  group('computeReplyPageFromCount', () {
    test('computes 1-based page from post-submit replyCount', () {
      expect(computeReplyPageFromCount(0), 1);
      expect(computeReplyPageFromCount(1), 1);
      expect(computeReplyPageFromCount(19), 1);
      expect(computeReplyPageFromCount(20), 2);
      expect(computeReplyPageFromCount(38), 2);
      expect(computeReplyPageFromCount(39), 3);
    });
  });

  group('parseShortcutActivator', () {
    test('parses single key and modifier combination', () {
      final esc = parseShortcutActivator('Escape');
      expect(esc, isNotNull);
      expect(esc!.trigger, LogicalKeyboardKey.escape);
      expect(esc.control, isFalse);

      final ctrlEnter = parseShortcutActivator('Control+Enter');
      expect(ctrlEnter, isNotNull);
      expect(ctrlEnter!.trigger, LogicalKeyboardKey.enter);
      expect(ctrlEnter.control, isTrue);
    });
  });

  group('normalizeUserHashForStorage', () {
    test('decodes percent-encoded cookies without losing bytes', () {
      const encoded =
          '%CD%02%74%4F%9B%49%B5%9C%0B%E0%9E%06%8C%9A%39%6A';
      final decoded = normalizeUserHashForStorage(encoded);
      expect(decoded, isNotEmpty);
      expect(decoded.codeUnitAt(0), 0xCD);
      expect(decoded.codeUnitAt(1), 0x02);
    });

    test('preserves raw non-ASCII bytes and strips CR/LF/NUL/DEL', () {
      final raw = String.fromCharCodes([0xCD, 0x0D, 0x0A, 0x00, 0x7F, 0xE0]);
      final normalized = normalizeUserHashForStorage(raw);
      expect(normalized.codeUnits, [0xCD, 0xE0]);
    });
  });

  group('SmoothScrollController & SmoothListView', () {
    Future<void> sendWheel(
      WidgetTester tester,
      Offset center,
      double dy,
    ) async {
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: center,
          scrollDelta: Offset(0, dy),
        ),
      );
      await tester.pump();
    }

    testWidgets('accumulates consecutive wheel deltas without dropping distance',
        (tester) async {
      final ctrl = SmoothScrollController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SmoothListView.builder(
              controller: ctrl,
              itemCount: 100,
              itemExtent: 50,
              itemBuilder: (_, i) => Text('Item $i'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final center = tester.getCenter(find.byType(SmoothListView));
      await sendWheel(tester, center, 120);
      await tester.pump(const Duration(milliseconds: 16));
      await sendWheel(tester, center, 120);
      await tester.pump(const Duration(milliseconds: 16));
      await sendWheel(tester, center, 120);
      await tester.pumpAndSettle();

      expect(ctrl.offset, closeTo(360.0, 1.0));
    });

    testWidgets('reverses direction cleanly from current position',
        (tester) async {
      final ctrl = SmoothScrollController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SmoothListView.builder(
              controller: ctrl,
              itemCount: 100,
              itemExtent: 50,
              itemBuilder: (_, i) => Text('Item $i'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final center = tester.getCenter(find.byType(SmoothListView));
      await sendWheel(tester, center, 400);
      await tester.pump(const Duration(milliseconds: 32));
      final midPos = ctrl.offset;
      expect(midPos, greaterThan(0));
      expect(midPos, lessThan(400));

      await sendWheel(tester, center, -100);
      await tester.pumpAndSettle();
      expect(ctrl.offset, closeTo((midPos - 100).clamp(0.0, 5000.0), 2.0));
    });

    testWidgets('ignores wheel events when smoothEnabled is false and jumpTo is instant',
        (tester) async {
      final ctrl = SmoothScrollController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SmoothListView.builder(
              controller: ctrl,
              itemCount: 100,
              itemExtent: 50,
              itemBuilder: (_, i) => Text('Item $i'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      ctrl.smoothEnabled = false;
      final center = tester.getCenter(find.byType(SmoothListView));
      await sendWheel(tester, center, 200);
      await tester.pumpAndSettle();
      expect(ctrl.offset, 0.0);

      ctrl.jumpTo(500);
      expect(ctrl.offset, 500.0);
    });
  });

  group('PostContent combined leaf regex rendering', () {
    testWidgets('renders ref, URL with trailing punct, dice prefix, and greentext',
        (tester) async {
      final settings = SettingsController(prefs: LocalPrefs());
      addTearDown(settings.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsController>.value(
          value: settings,
          child: const MaterialApp(
            home: Scaffold(
              body: PostContent(
                postId: 1,
                text:
                    '>green line\nCheck >>No.12345 and https://example.com/a?b=1。 Roll 2[1,6]!',
              ),
            ),
          ),
        ),
      );

      final richText = tester.widget<Text>(find.byType(Text).first);
      final plain = richText.textSpan!.toPlainText();
      expect(plain, contains('>green line'));
      expect(plain, contains('>>No.12345'));
      expect(plain, contains('https://example.com/a?b=1。'));
      expect(plain, contains('2[1,6]!'));

      // Verify bold span for dice prefix "2"
      final spans = <TextSpan>[];
      richText.textSpan!.visitChildren((span) {
        if (span is TextSpan) spans.add(span);
        return true;
      });
      final diceSpan = spans.firstWhere((s) => s.text == '2');
      expect(diceSpan.style?.fontWeight, FontWeight.bold);

      // Verify URL span does not include trailing CJK period "。"
      final urlSpan =
          spans.firstWhere((s) => s.text == 'https://example.com/a?b=1');
      expect(urlSpan.style?.decoration, TextDecoration.underline);
    });
  });
}
