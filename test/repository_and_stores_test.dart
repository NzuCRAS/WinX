import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import 'package:xdnmb_client/src/data/clipboard_image.dart';
import 'package:xdnmb_client/src/data/cookie_store.dart';
import 'package:xdnmb_client/src/data/draft_store.dart';
import 'package:xdnmb_client/src/data/post_history_store.dart';
import 'package:xdnmb_client/src/data/update_service.dart';
import 'package:xdnmb_client/src/data/window_bounds_store.dart';
import 'package:xdnmb_client/src/data/xdnmb_repository.dart';
import 'package:xdnmb_client/src/ui/widgets/update_changelog_dialog.dart';

Thread _fakeThread(int id, {required String content}) {
  return Thread(
    Post(
      id: id,
      forumId: 4,
      replyCount: 0,
      image: '',
      imageExtension: '',
      postTime: DateTime.utc(2026, 1, 1),
      userHash: 'POHASH',
      name: '无名氏',
      title: 'T$id',
      content: content,
    ),
    const <Post>[],
    null,
  );
}

final class _FakeXdnmbApi extends XdnmbApi {
  int getThreadCalls = 0;
  int getOnlyPoThreadCalls = 0;
  final Duration delay;
  String Function(int id, int page, bool onlyPo)? contentBuilder;

  _FakeXdnmbApi({this.delay = Duration.zero, this.contentBuilder}) : super();

  @override
  Future<Thread> getThread(int mainPostId, {int page = 1, String? cookie}) async {
    getThreadCalls++;
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    final content =
        contentBuilder?.call(mainPostId, page, false) ?? 'thread-$mainPostId-p$page';
    return _fakeThread(mainPostId, content: content);
  }

  @override
  Future<Thread> getOnlyPoThread(int mainPostId,
      {int page = 1, String? cookie}) async {
    getOnlyPoThreadCalls++;
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    final content =
        contentBuilder?.call(mainPostId, page, true) ?? 'po-$mainPostId-p$page';
    return _fakeThread(mainPostId, content: content);
  }
}

final class _FakeSecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> _data = <String, String>{};
  static const Duration _ioDelay = Duration(milliseconds: 10);

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await Future<void>.delayed(_ioDelay);
    return _data[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await Future<void>.delayed(_ioDelay);
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await Future<void>.delayed(_ioDelay);
    _data.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('XdnmbRepository', () {
    test('caches getThreadPage hits and forceRefresh bypasses cache', () async {
      var version = 1;
      final fakeApi = _FakeXdnmbApi(
        contentBuilder: (id, page, _) => 'v$version-$id-p$page',
      );
      final repo = XdnmbRepository(fakeApi);
      addTearDown(repo.dispose);

      final first = await repo.getThreadPage(100, 1);
      final second = await repo.getThreadPage(100, 1);
      expect(fakeApi.getThreadCalls, 1);
      expect(first.mainPost.content, 'v1-100-p1');
      expect(second.mainPost.content, 'v1-100-p1');

      version = 2;
      final refreshed = await repo.getThreadPage(100, 1, forceRefresh: true);
      expect(fakeApi.getThreadCalls, 2);
      expect(refreshed.mainPost.content, 'v2-100-p1');

      final cachedAfterRefresh = await repo.getThreadPage(100, 1);
      expect(fakeApi.getThreadCalls, 2);
      expect(cachedAfterRefresh.mainPost.content, 'v2-100-p1');
    });

    test('deduplicates concurrent in-flight requests via single-flight',
        () async {
      final fakeApi = _FakeXdnmbApi(delay: const Duration(milliseconds: 40));
      final repo = XdnmbRepository(fakeApi);
      addTearDown(repo.dispose);

      final results = await Future.wait([
        repo.getThreadPage(200, 1),
        repo.getThreadPage(200, 1),
      ]);
      expect(fakeApi.getThreadCalls, 1);
      expect(results[0].mainPost.content, 'thread-200-p1');
      expect(results[1].mainPost.content, 'thread-200-p1');
    });

    test('keeps normal and only-PO thread caches isolated and clears both',
        () async {
      final fakeApi = _FakeXdnmbApi();
      final repo = XdnmbRepository(fakeApi);
      addTearDown(repo.dispose);

      repo.startThreadSession(300, false);
      repo.startThreadSession(300, true);

      final normal = await repo.getThreadPage(300, 1);
      final onlyPo = await repo.getOnlyPoThreadPage(300, 1);
      expect(normal.mainPost.content, 'thread-300-p1');
      expect(onlyPo.mainPost.content, 'po-300-p1');
      expect(fakeApi.getThreadCalls, 1);
      expect(fakeApi.getOnlyPoThreadCalls, 1);

      repo.clearCaches();

      await repo.getThreadPage(300, 1);
      await repo.getOnlyPoThreadPage(300, 1);
      expect(fakeApi.getThreadCalls, 2);
      expect(fakeApi.getOnlyPoThreadCalls, 2);
    });
  });

  group('CookieStore concurrent write serialization', () {
    test('preserves all 5 concurrently upserted slots with single defaults',
        () async {
      final storage = _FakeSecureStorage();
      final store = CookieStore(storage: storage);

      await Future.wait([
        for (var i = 1; i <= 5; i++)
          store.upsertSlot(userHash: 'hash_user_$i', name: 'Cookie $i'),
      ]);

      final slots = await store.readSlots();
      expect(slots.length, 5);
      expect(
        slots.map((s) => s.userHash).toSet(),
        {for (var i = 1; i <= 5; i++) 'hash_user_$i'},
      );
      expect(slots.where((s) => s.isDefaultPost).length, 1);
      expect(slots.where((s) => s.isDefaultAuth).length, 1);
    });
  });

  group('DraftStore per-target isolation', () {
    test('isolates forum and thread drafts and supports legacy fallback',
        () async {
      const store = DraftStore();

      await store.write(
        isReply: false,
        targetId: 1,
        draft: const ComposerDraft(title: 'F1', content: 'forum-1'),
      );
      await store.write(
        isReply: false,
        targetId: 2,
        draft: const ComposerDraft(title: 'F2', content: 'forum-2'),
      );
      await store.write(
        isReply: true,
        targetId: 100,
        draft: const ComposerDraft(content: 'thread-100'),
      );
      await store.write(
        isReply: true,
        targetId: 200,
        draft: const ComposerDraft(content: 'thread-200'),
      );
      await store.write(
        isReply: true,
        draft: const ComposerDraft(content: 'legacy-reply'),
      );

      expect((await store.read(isReply: false, targetId: 1))?.content, 'forum-1');
      expect((await store.read(isReply: false, targetId: 2))?.content, 'forum-2');
      expect((await store.read(isReply: true, targetId: 100))?.content, 'thread-100');
      expect((await store.read(isReply: true, targetId: 200))?.content, 'thread-200');
      expect((await store.read(isReply: true))?.content, 'legacy-reply');

      await store.clear(isReply: true, targetId: 100);
      expect(await store.read(isReply: true, targetId: 100), isNull);
      expect((await store.read(isReply: true, targetId: 200))?.content, 'thread-200');
      expect((await store.read(isReply: true))?.content, 'legacy-reply');
    });
  });

  group('UpdateService.applyProxyUrl & isSupportedImagePath', () {
    test('applies proxy URL rules properly', () {
      const raw =
          'https://github.com/NzuCRAS/WinX/releases/download/v1.3.2/WinX-v1.3.2-windows-x64.zip';
      expect(UpdateService.applyProxyUrl(raw, null), raw);
      expect(UpdateService.applyProxyUrl(raw, '   '), raw);
      expect(
        UpdateService.applyProxyUrl(raw, 'https://gh-proxy.com/'),
        'https://gh-proxy.com/$raw',
      );
      expect(
        UpdateService.applyProxyUrl(raw, 'https://gh-proxy.com'),
        'https://gh-proxy.com/$raw',
      );
      expect(
        UpdateService.applyProxyUrl(raw, 'https://mirror.example/?target={url}'),
        'https://mirror.example/?target=$raw',
      );
    });

    test('validates supported image extensions case-insensitively', () {
      expect(isSupportedImagePath(r'C:\a\b.png'), isTrue);
      expect(isSupportedImagePath(r'C:\a\b.JPG'), isTrue);
      expect(isSupportedImagePath(r'C:\a\b.webp'), isTrue);
      expect(isSupportedImagePath(r'C:\a\b.gif'), isTrue);
      expect(isSupportedImagePath(r'C:\a\b.txt'), isFalse);
      expect(isSupportedImagePath(r'C:\a\b.exe'), isFalse);
      expect(isSupportedImagePath(r'C:\a\noext'), isFalse);
    });
  });

  group('ChangelogMarkdownText', () {
    testWidgets('renders headings, bullets, bold, inline code, and URLs',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ChangelogMarkdownText(
              changelog:
                  '## 新功能\n- 支持 **拖拽发图** 与 `Ctrl+V`\n- 详情见 https://example.com/release。',
            ),
          ),
        ),
      );

      final rich = tester.widget<SelectableText>(find.byType(SelectableText));
      final plain = rich.textSpan!.toPlainText();
      expect(plain, contains('新功能'));
      expect(plain, contains('• 支持 拖拽发图 与  Ctrl+V '));
      expect(plain, contains('https://example.com/release。'));

      final spans = <TextSpan>[];
      rich.textSpan!.visitChildren((s) {
        if (s is TextSpan) spans.add(s);
        return true;
      });
      expect(
        spans.any(
          (s) => s.text == '拖拽发图' && s.style?.fontWeight == FontWeight.w700,
        ),
        isTrue,
      );
      expect(
        spans.any(
          (s) => s.text == ' Ctrl+V ' && s.style?.fontFamily == 'monospace',
        ),
        isTrue,
      );
      expect(
        spans.any(
          (s) =>
              s.text == 'https://example.com/release' &&
              s.style?.decoration == TextDecoration.underline,
        ),
        isTrue,
      );
    });
  });

  group('WindowBoundsStore', () {
    test('round-trips valid bounds including negative multi-monitor x',
        () async {
      const store = WindowBoundsStore();
      const bounds = WindowBounds(
        width: 1400,
        height: 900,
        x: -1200,
        y: 80,
        maximized: true,
      );
      await store.write(bounds);

      final restored = await store.read();
      expect(restored, isNotNull);
      expect(restored!.width, 1400);
      expect(restored.height, 900);
      expect(restored.x, -1200);
      expect(restored.y, 80);
      expect(restored.maximized, isTrue);

      await store.clear();
      expect(await store.read(), isNull);
    });

    test('rejects undersized, NaN, and corrupted JSON bounds', () async {
      const store = WindowBoundsStore();
      await store.write(const WindowBounds(width: 200, height: 100));
      expect(await store.read(), isNull);

      expect(
        const WindowBounds(width: double.nan, height: 800).isValid,
        isFalse,
      );
      expect(WindowBounds.fromJson({'width': 100, 'height': 600}), isNull);

      SharedPreferences.setMockInitialValues(
        {'xdnmb.windowBounds.v1': '{invalid-json'},
      );
      expect(await store.read(), isNull);
    });
  });

  group('PostHistoryStore.removeMany', () {
    test('deletes only specified row ids via SQLite', () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;

      final store = PostHistoryStore();
      await store.clear();

      final baseTime = DateTime.utc(2026, 2, 1);
      await store.record(
        PostHistoryEntry(isReply: false, content: 'keep-me', postedAt: baseTime),
      );
      await store.record(
        PostHistoryEntry(
          isReply: true,
          content: 'del-1',
          postedAt: baseTime.add(const Duration(seconds: 1)),
        ),
      );
      await store.record(
        PostHistoryEntry(
          isReply: true,
          content: 'del-2',
          postedAt: baseTime.add(const Duration(seconds: 2)),
        ),
      );

      final all = await store.readAll();
      expect(all.length, 3);
      final toDelete = all
          .where((e) => e.content.startsWith('del-'))
          .map((e) => e.id!)
          .toList();
      expect(toDelete.length, 2);

      await store.removeMany(toDelete);
      final remaining = await store.readAll();
      expect(remaining.length, 1);
      expect(remaining.single.content, 'keep-me');

      await store.clear();
    });
  });
}
