import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:xdnmb_client/src/data/app_settings.dart';
import 'package:xdnmb_client/src/data/cookie_store.dart';
import 'package:xdnmb_client/src/data/history_store.dart';
import 'package:xdnmb_client/src/ui/pages/settings/shortcut_settings_page.dart';
import 'package:xdnmb_client/src/ui/widgets/composer_panel.dart';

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
}
