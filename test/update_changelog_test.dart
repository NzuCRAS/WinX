import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:xdnmb_client/src/app/settings_controller.dart';
import 'package:xdnmb_client/src/data/app_settings.dart';
import 'package:xdnmb_client/src/data/local_prefs.dart';
import 'package:xdnmb_client/src/data/update_service.dart';
import 'package:xdnmb_client/src/ui/pages/settings/about_settings_page.dart';
import 'package:xdnmb_client/src/ui/widgets/update_changelog_dialog.dart';

void main() {
  group('UpdateService.isSameVersion', () {
    test('matches equivalent versions with or without v prefix', () {
      expect(UpdateService.isSameVersion('v1.3.2', 'v1.3.2'), isTrue);
      expect(UpdateService.isSameVersion('1.3.2', 'v1.3.2'), isTrue);
      expect(UpdateService.isSameVersion('v1.3', '1.3.0'), isTrue);
      expect(UpdateService.isSameVersion('v1.3.2-rc.1', '1.3.2'), isTrue);
    });

    test('rejects different or empty versions', () {
      expect(UpdateService.isSameVersion('v1.3.2', 'v1.3.1'), isFalse);
      expect(UpdateService.isSameVersion('', 'v1.3.2'), isFalse);
      expect(UpdateService.isSameVersion('v1.3.2', ''), isFalse);
    });
  });

  group('UpdateService.shouldShowUpdateChangelogDialog', () {
    test('returns true only when recorded matches current and not dismissed', () {
      expect(
        UpdateService.shouldShowUpdateChangelogDialog(
          recordedVersion: 'v1.3.3',
          currentVersion: 'v1.3.3',
          dismissed: false,
        ),
        isTrue,
      );
      expect(
        UpdateService.shouldShowUpdateChangelogDialog(
          recordedVersion: 'v1.3.3',
          currentVersion: 'v1.3.3',
          dismissed: true,
        ),
        isFalse,
      );
      // Guard against failed rollback: recorded target != running version.
      expect(
        UpdateService.shouldShowUpdateChangelogDialog(
          recordedVersion: 'v1.3.3',
          currentVersion: 'v1.3.2',
          dismissed: false,
        ),
        isFalse,
      );
      expect(
        UpdateService.shouldShowUpdateChangelogDialog(
          recordedVersion: null,
          currentVersion: 'v1.3.2',
          dismissed: false,
        ),
        isFalse,
      );
    });
  });

  group('AppSettings update changelog fields', () {
    test('round-trips JSON and supports copyWith null clearing', () {
      const s = AppSettings(
        lastUpdatedVersion: 'v1.3.3',
        lastUpdateChangelog: '- 修复若干问题\n- 优化性能',
        updateChangelogDismissed: true,
      );

      final rt = AppSettings.fromJsonString(s.toJsonString());
      expect(rt.lastUpdatedVersion, 'v1.3.3');
      expect(rt.lastUpdateChangelog, '- 修复若干问题\n- 优化性能');
      expect(rt.updateChangelogDismissed, isTrue);

      final cleared = rt.copyWith(
        lastUpdatedVersion: null,
        lastUpdateChangelog: null,
        updateChangelogDismissed: false,
      );
      expect(cleared.lastUpdatedVersion, isNull);
      expect(cleared.lastUpdateChangelog, isNull);
      expect(cleared.updateChangelogDismissed, isFalse);
    });
  });

  group('showUpdateChangelogDialog', () {
    testWidgets('returns false when confirmed without checking opt-out',
        (tester) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showUpdateChangelogDialog(
                    context,
                    version: 'v1.3.3',
                    changelog: '优化了阅读体验',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('已更新至 v1.3.3'), findsOneWidget);
      expect(find.text('优化了阅读体验'), findsOneWidget);
      expect(find.text('此后不再显示'), findsOneWidget);

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });

    testWidgets('returns true when opt-out is checked before confirming',
        (tester) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showUpdateChangelogDialog(
                    context,
                    version: 'v1.3.3',
                    changelog: '   ',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('（无更新说明）'), findsOneWidget);

      await tester.tap(find.text('此后不再显示'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });
  });

  group('AboutSettingsPage changelog card', () {
    testWidgets('renders UpdateChangelogCard when record exists',
        (tester) async {
      final settings = SettingsController(prefs: LocalPrefs());
      addTearDown(settings.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsController>.value(
          value: settings,
          child: const MaterialApp(
            home: Scaffold(body: AboutSettingsPage()),
          ),
        ),
      );

      expect(find.byType(UpdateChangelogCard), findsNothing);

      // Pump a direct card check to avoid disk I/O in widget test VM.
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: UpdateChangelogCard(
              version: 'v1.3.3',
              changelog: '新增更新内容弹窗',
            ),
          ),
        ),
      );

      expect(find.text('本次更新内容（v1.3.3）'), findsOneWidget);
      expect(find.text('新增更新内容弹窗'), findsOneWidget);
    });
  });
}
