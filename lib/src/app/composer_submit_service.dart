import 'package:xdnmb_api/xdnmb_api.dart' as api;

import '../data/post_history_store.dart';
import 'app_state.dart';

/// Result of submitting a new thread or reply from either the embedded panel
/// or the detached composer sub-window.
final class ComposerSubmitResult {
  final int? mainPostId;

  const ComposerSubmitResult({this.mainPostId});
}

/// Computes the 1-based page containing the latest reply given a thread's
/// [replyCount] (after the reply has already been posted and refetched).
int computeReplyPageFromCount(int replyCount) =>
    replyCount > 0 ? ((replyCount - 1) ~/ 19) + 1 : 1;

/// Submits a new thread or reply and records post history (best-effort).
///
/// Throws on network/API failure during the submission itself. History
/// resolution and persistence never throw.
Future<ComposerSubmitResult> submitComposerPost({
  required AppState app,
  required String cookie,
  required bool isReply,
  required int? forumId,
  required int? mainPostId,
  required String content,
  required String? title,
  required String? imagePath,
  required bool watermark,
  bool awaitHistory = false,
}) async {
  var resolvedMainPostId = mainPostId;

  if (!isReply) {
    final fid = forumId!;
    if (imagePath == null) {
      await app.api.postNewThread(
        forumId: fid,
        content: content,
        title: title,
        watermark: watermark,
        cookie: cookie,
      );
    } else {
      await app.api.postNewThreadWithImage(
        forumId: fid,
        content: content,
        imageFile: imagePath,
        title: title,
        watermark: watermark,
        cookie: cookie,
      );
    }
    try {
      final last = await app.api.getLastPost(cookie: cookie);
      if (last?.id != null) resolvedMainPostId = last!.id;
    } catch (_) {
      // ignore: best-effort only
    }
  } else {
    final mid = resolvedMainPostId!;
    if (imagePath == null) {
      await app.api.replyThread(
        mainPostId: mid,
        content: content,
        title: title,
        watermark: watermark,
        cookie: cookie,
      );
    } else {
      await app.api.replyThreadWithImage(
        mainPostId: mid,
        content: content,
        imageFile: imagePath,
        title: title,
        watermark: watermark,
        cookie: cookie,
      );
    }
  }

  final historyFuture = recordPostHistory(
    app: app,
    isReply: isReply,
    forumId: forumId,
    mainPostId: resolvedMainPostId,
    content: content,
    title: title,
  );
  if (awaitHistory) {
    await historyFuture;
  }

  return ComposerSubmitResult(mainPostId: resolvedMainPostId);
}

/// Best-effort post history recording shared between panel and sub-window.
Future<void> recordPostHistory({
  required AppState app,
  required bool isReply,
  required int? forumId,
  required int? mainPostId,
  required String content,
  required String? title,
}) async {
  try {
    api.Thread? threadHead;
    if (mainPostId != null) {
      try {
        threadHead =
            await app.repo.getThreadPage(mainPostId, 1, forceRefresh: true);
      } catch (_) {
        // ignore: best-effort only
      }
    }

    int? replyPostId;
    int? replyPage;
    if (isReply && mainPostId != null) {
      try {
        final rc = threadHead?.mainPost.replyCount ?? 0;
        final lastPage = computeReplyPageFromCount(rc);
        replyPage = lastPage;
        final lastThread = await app.repo
            .getThreadPage(mainPostId, lastPage, forceRefresh: true);
        if (lastThread.replies.isNotEmpty) {
          replyPostId = lastThread.replies
              .reduce((a, b) => a.id > b.id ? a : b)
              .id;
        }
      } catch (_) {
        // ignore: best-effort only
      }
    }

    final store = PostHistoryStore();
    await store.record(
      PostHistoryEntry(
        isReply: isReply,
        forumId: forumId,
        mainPostId: mainPostId,
        replyPostId: replyPostId,
        title: title,
        content: content,
        postedAt: DateTime.now(),
        threadUserHash: threadHead?.mainPost.userHash.trim().isEmpty == true
            ? null
            : threadHead?.mainPost.userHash.trim(),
        threadIsAdmin: threadHead?.mainPost.isAdmin,
        threadPostTime: threadHead?.mainPost.postTime,
        threadReplyCount: threadHead?.mainPost.replyCount,
        threadThumbImageUrl: threadHead?.mainPost.thumbImageUrl,
        threadContent: threadHead?.mainPost.content,
        replyPage: replyPage,
      ),
    );
  } catch (_) {
    // ignore: best-effort only
  }
}
