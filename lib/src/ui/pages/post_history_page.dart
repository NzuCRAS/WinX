import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../../app/app_state.dart';
import '../../app/composer_controller.dart';
import '../../app/settings_controller.dart';
import '../../data/post_history_store.dart';
import '../widgets/cdn_fallback_image.dart';
import '../widgets/list_preview.dart';
import '../widgets/smooth_scroll.dart';
import '../widgets/thread_list_item.dart';
import 'thread_page.dart';

final class PostHistoryPage extends StatefulWidget {
  const PostHistoryPage({super.key});

  @override
  State<PostHistoryPage> createState() => _PostHistoryPageState();
}

final class _PostHistoryPageState extends State<PostHistoryPage>
    with SingleTickerProviderStateMixin {
  final _store = PostHistoryStore();
  late Future<List<PostHistoryEntry>> _future;
  late final TabController _tabController;

  /// Cached best-effort fetched thread heads for reply entries.
  ///
  /// Key: mainPostId
  final Map<int, PostHistoryEntry> _threadHeadCache =
      <int, PostHistoryEntry>{};
  final _threadScrollController = SmoothScrollController();
  final _replyScrollController = SmoothScrollController();

  // Search state
  bool _searchMode = false;
  final _searchController = TextEditingController();
  String _searchQuery = '';

  // Multi-select state (stores SQLite row ids)
  bool _selectionMode = false;
  final ValueNotifier<Set<int>> _selectedIds = ValueNotifier<Set<int>>({});

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _future = _store.readAll();
  }

  void _reload() {
    _threadHeadCache.clear();
    final next = _store.readAll();
    setState(() {
      _future = next;
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    _selectedIds.dispose();
    _threadScrollController.dispose();
    _replyScrollController.dispose();
    super.dispose();
  }

  bool _matchesQuery(PostHistoryEntry e, String query) {
    if (query.isEmpty) return true;
    final lower = query.toLowerCase();
    final haystack = [
      e.content,
      e.title ?? '',
      e.threadContent ?? '',
      e.threadUserHash ?? '',
      e.mainPostId?.toString() ?? '',
      e.replyPostId?.toString() ?? '',
    ].join('\n').toLowerCase();
    return haystack.contains(lower);
  }

  List<PostHistoryEntry> _currentTabFilteredItems(
    List<PostHistoryEntry> all,
  ) {
    final wantReply = _tabController.index == 1;
    return all
        .where((e) => e.isReply == wantReply && _matchesQuery(e, _searchQuery))
        .toList(growable: false);
  }

  void _toggleSearchMode() {
    setState(() {
      _searchMode = !_searchMode;
      if (!_searchMode) {
        _searchController.clear();
        _searchQuery = '';
      }
    });
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) {
        _selectedIds.value = {};
      }
    });
  }

  void _toggleId(int? id) {
    if (id == null) return;
    final next = Set<int>.from(_selectedIds.value);
    if (!next.remove(id)) {
      next.add(id);
    }
    _selectedIds.value = next;
  }

  void _toggleSelectAll(List<PostHistoryEntry> items) {
    final ids = items.map((e) => e.id).whereType<int>().toSet();
    final current = _selectedIds.value;
    if (ids.isNotEmpty && ids.every(current.contains)) {
      _selectedIds.value = current.difference(ids);
    } else {
      _selectedIds.value = {...current, ...ids};
    }
  }

  void _toggleInvertSelection(List<PostHistoryEntry> items) {
    final ids = items.map((e) => e.id).whereType<int>().toSet();
    final current = _selectedIds.value;
    final next = Set<int>.from(current);
    for (final id in ids) {
      if (!next.remove(id)) {
        next.add(id);
      }
    }
    _selectedIds.value = next;
  }

  Future<void> _batchRemove() async {
    final ids = _selectedIds.value.toList();
    if (ids.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('批量删除发言历史'),
        content: Text('确定删除选中的 ${ids.length} 条记录吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _store.removeMany(ids);
    if (!mounted) return;
    _selectedIds.value = {};
    setState(() => _selectionMode = false);
    _reload();
  }

  Future<void> _confirmRemoveAt(int storeIndex, PostHistoryEntry e) async {
    final where = e.isReply
        ? '回串 No.${e.mainPostId ?? '-'}'
        : '发串 fid=${e.forumId ?? '-'}';
    final title = (e.title == null || e.title!.trim().isEmpty)
        ? where
        : '${e.title!.trim()}（$where）';

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除记录？'),
        content: Text('将移除：$title'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (e.id != null) {
      await _store.removeById(e.id!);
    } else {
      await _store.removeAt(storeIndex);
    }
    _reload();
  }

  Future<PostHistoryEntry?> _ensureThreadHeadFor(PostHistoryEntry reply) async {
    final tid = reply.mainPostId;
    if (tid == null) return null;

    // Already has enough info.
    final hasLocal = (reply.threadContent?.trim().isNotEmpty == true) ||
        (reply.threadUserHash?.trim().isNotEmpty == true) ||
        (reply.threadThumbImageUrl?.trim().isNotEmpty == true);
    if (hasLocal) return reply;

    final cached = _threadHeadCache[tid];
    if (cached != null) return cached;

    try {
      // Use a lightweight fetch: thread page #1.
      final head = await (context.read<AppState>()).repo
          .getThreadPage(tid, 1, forceRefresh: false);

      final mainPost = head.mainPost;
      final filled = PostHistoryEntry(
        id: reply.id,
        isReply: reply.isReply,
        content: reply.content,
        postedAt: reply.postedAt,
        mainPostId: reply.mainPostId,
        replyPostId: reply.replyPostId,
        forumId: reply.forumId,
        title: reply.title,
        threadUserHash:
            mainPost.userHash.trim().isEmpty ? null : mainPost.userHash.trim(),
        threadIsAdmin: mainPost.isAdmin,
        threadPostTime: mainPost.postTime,
        threadReplyCount: mainPost.replyCount,
        threadThumbImageUrl: mainPost.thumbImageUrl,
        threadContent: mainPost.content,
        replyPage: reply.replyPage,
      );
      _threadHeadCache[tid] = filled;
      return filled;
    } catch (_) {
      // ignore: best-effort only
      return null;
    }
  }

  Future<void> _showDebugDump() async {
    final text = await _store.debugDump();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('发言历史（调试导出）'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: SelectableText(text),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (!dialogContext.mounted) return;
              Navigator.of(dialogContext).pop();
              if (!mounted) return;
              messenger.showSnackBar(
                const SnackBar(content: Text('已复制到剪贴板')),
              );
            },
            child: const Text('复制并关闭'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Widget _wrapSelectable({
    required PostHistoryEntry entry,
    required Widget child,
  }) {
    if (!_selectionMode) return child;
    final id = entry.id;
    return Row(
      children: [
        ValueListenableBuilder<Set<int>>(
          valueListenable: _selectedIds,
          builder: (context, selectedIds, _) {
            return Checkbox(
              value: id != null && selectedIds.contains(id),
              onChanged: id == null ? null : (_) => _toggleId(id),
            );
          },
        ),
        Expanded(child: child),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: _selectionMode
            ? IconButton(
                tooltip: '退出多选',
                onPressed: _toggleSelectionMode,
                icon: const Icon(Icons.close),
              )
            : null,
        title: _selectionMode
            ? ValueListenableBuilder<Set<int>>(
                valueListenable: _selectedIds,
                builder: (context, selectedIds, _) {
                  return Text('已选中 ${selectedIds.length} 项');
                },
              )
            : _searchMode
                ? TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: '搜索发言内容、标题或串号…',
                      border: InputBorder.none,
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  )
                : const Text('发言历史'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: '发串'),
            Tab(text: '回串'),
          ],
        ),
        actions: _selectionMode
            ? [
                IconButton(
                  tooltip: '全选当前标签页',
                  onPressed: () async {
                    final all = await _future;
                    if (!mounted) return;
                    _toggleSelectAll(_currentTabFilteredItems(all));
                  },
                  icon: const Icon(Icons.select_all),
                ),
                IconButton(
                  tooltip: '反选当前标签页',
                  onPressed: () async {
                    final all = await _future;
                    if (!mounted) return;
                    _toggleInvertSelection(_currentTabFilteredItems(all));
                  },
                  icon: const Icon(Icons.flip),
                ),
                ValueListenableBuilder<Set<int>>(
                  valueListenable: _selectedIds,
                  builder: (context, selectedIds, _) {
                    return IconButton(
                      tooltip: '删除选中',
                      onPressed: selectedIds.isEmpty ? null : _batchRemove,
                      icon: const Icon(Icons.delete),
                    );
                  },
                ),
              ]
            : _searchMode
                ? [
                    IconButton(
                      tooltip: '关闭搜索',
                      onPressed: _toggleSearchMode,
                      icon: const Icon(Icons.close),
                    ),
                  ]
                : [
                    IconButton(
                      tooltip: '搜索',
                      onPressed: _toggleSearchMode,
                      icon: const Icon(Icons.search),
                    ),
                    IconButton(
                      tooltip: '多选',
                      onPressed: _toggleSelectionMode,
                      icon: const Icon(Icons.checklist),
                    ),
                    IconButton(
                      tooltip: '刷新',
                      onPressed: _reload,
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      tooltip: '导出调试信息',
                      onPressed: _showDebugDump,
                      icon: const Icon(Icons.bug_report_outlined),
                    ),
                    IconButton(
                      tooltip: '清空',
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('清空发言历史？'),
                            content: const Text('将删除全部发串与回串历史记录，无法恢复。'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('取消'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('清空'),
                              ),
                            ],
                          ),
                        );
                        if (ok != true) return;
                        await _store.clear();
                        if (!mounted) return;
                        _reload();
                      },
                      icon: const Icon(Icons.delete_sweep_outlined),
                    ),
                  ],
      ),
      body: FutureBuilder<List<PostHistoryEntry>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text('加载失败：${snap.error}'));
          }

          final all = snap.data ?? const [];
          final newThreads = <({PostHistoryEntry e, int index})>[];
          final replies = <({PostHistoryEntry e, int index})>[];
          for (var i = 0; i < all.length; i++) {
            final e = all[i];
            if (!_matchesQuery(e, _searchQuery)) continue;
            if (e.isReply) {
              replies.add((e: e, index: i));
            } else {
              newThreads.add((e: e, index: i));
            }
          }

          Widget buildThreadList(
              List<({PostHistoryEntry e, int index})> items) {
            if (items.isEmpty) {
              return Center(
                child: Text(_searchQuery.isEmpty ? '（空）' : '未找到匹配记录'),
              );
            }
            return ExcludeSemantics(
              child: SmoothListView.separated(
                controller: _threadScrollController,
                addSemanticIndexes: false,
                itemCount: items.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final e = items[i].e;
                  final storeIndex = items[i].index;

                  final where = e.isReply
                      ? '回串 No.${e.mainPostId ?? '-'}'
                      : '发串 fid=${e.forumId ?? '-'}';
                  final mainTitle = (e.title == null || e.title!.trim().isEmpty)
                      ? null
                      : e.title!.trim();

                  final hasThreadHead = e.mainPostId != null &&
                      (e.threadContent?.trim().isNotEmpty == true ||
                          e.threadUserHash?.trim().isNotEmpty == true ||
                          e.threadThumbImageUrl?.trim().isNotEmpty == true);

                  Widget buildMainCard() {
                    final card = ThreadListItem(
                      thumbUrl: null,
                      title: mainTitle,
                      content: e.content,
                      cookie: e.isReply ? '[reply]$where' : where,
                      time: e.postedAt,
                      onTap: () {
                        if (_selectionMode) {
                          _toggleId(e.id);
                          return;
                        }
                        if (!e.isReply && e.mainPostId != null) {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => ThreadPage(
                                mainPostId: e.mainPostId!,
                                title: e.title,
                              ),
                            ),
                          );
                          return;
                        }
                        if (e.isReply && e.mainPostId != null) {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => ThreadPage(
                                mainPostId: e.mainPostId!,
                                title: e.title,
                                flashPostId: e.replyPostId,
                                initialPage: e.replyPage,
                              ),
                            ),
                          );
                          return;
                        }
                        if (!e.isReply && e.forumId != null) {
                          final composer = context.read<ComposerController>();
                          composer.openPanel(
                            ComposerArgs(
                              mode: ComposerMode.newThread,
                              forumId: e.forumId!,
                              initialContent: e.content,
                            ),
                          );
                        }
                      },
                    );
                    if (!e.isReply) return card;

                    final cs = Theme.of(context).colorScheme;
                    return Padding(
                      padding: const EdgeInsets.only(left: 18),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            width: 4,
                            decoration: BoxDecoration(
                              color: cs.error.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: card),
                        ],
                      ),
                    );
                  }

                  Widget buildThreadHeadCard() {
                    final tid = e.mainPostId;
                    if (tid == null) return const SizedBox.shrink();

                    final rawTitle = e.title?.trim() ?? '';
                    final title = rawTitle.isEmpty || rawTitle == '无标题'
                        ? null
                        : rawTitle;

                    return Opacity(
                      opacity: 0.92,
                      child: ThreadListItem(
                        thumbUrl: e.threadThumbImageUrl,
                        title: title,
                        content: (e.threadContent == null ||
                                e.threadContent!.trim().isEmpty)
                            ? 'No.$tid'
                            : e.threadContent!.trim(),
                        cookie: e.threadUserHash?.trim() ?? '',
                        time: e.threadPostTime ?? e.postedAt,
                        isAdmin: e.threadIsAdmin ?? false,
                        onTap: () {
                          if (_selectionMode) {
                            _toggleId(e.id);
                            return;
                          }
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => ThreadPage(
                                mainPostId: tid,
                                title: title,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  }

                  if (!e.isReply) {
                    final body = InkWell(
                      onTap: _selectionMode ? () => _toggleId(e.id) : null,
                      onSecondaryTap: _selectionMode
                          ? null
                          : () {
                              // ignore: discarded_futures
                              _confirmRemoveAt(storeIndex, e);
                            },
                      child: hasThreadHead
                          ? buildThreadHeadCard()
                          : ThreadListItem(
                              thumbUrl: null,
                              title: mainTitle,
                              content: e.content,
                              cookie: where,
                              time: e.postedAt,
                              onTap: () {
                                if (_selectionMode) {
                                  _toggleId(e.id);
                                  return;
                                }
                                final tid = e.mainPostId;
                                if (tid == null) return;
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (context) => ThreadPage(
                                      mainPostId: tid,
                                      title: e.title,
                                    ),
                                  ),
                                );
                              },
                            ),
                    );
                    return _wrapSelectable(entry: e, child: body);
                  }

                  final body = InkWell(
                    onTap: _selectionMode ? () => _toggleId(e.id) : null,
                    onSecondaryTap: _selectionMode
                        ? null
                        : () {
                            // ignore: discarded_futures
                            _confirmRemoveAt(storeIndex, e);
                          },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        buildMainCard(),
                        if (e.isReply && e.mainPostId != null) ...[
                          const Divider(height: 1),
                          if (hasThreadHead)
                            buildThreadHeadCard()
                          else
                            FutureBuilder<PostHistoryEntry?>(
                              key: ValueKey<int>(e.mainPostId!),
                              future: _ensureThreadHeadFor(e),
                              builder: (context, snap) {
                                final filled = snap.data;
                                if (filled == null) {
                                  final tid = e.mainPostId;
                                  if (tid == null) {
                                    return const SizedBox.shrink();
                                  }
                                  return Opacity(
                                    opacity: 0.86,
                                    child: ThreadListItem(
                                      thumbUrl: null,
                                      title: null,
                                      content: 'No.$tid',
                                      cookie: '',
                                      time: e.postedAt,
                                      onTap: () {
                                        if (_selectionMode) {
                                          _toggleId(e.id);
                                          return;
                                        }
                                        Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (context) => ThreadPage(
                                              mainPostId: tid,
                                              title: e.title,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  );
                                }

                                return Opacity(
                                  opacity: 0.92,
                                  child: ThreadListItem(
                                    thumbUrl: filled.threadThumbImageUrl,
                                    title: (filled.title?.trim().isEmpty ??
                                            true)
                                        ? null
                                        : filled.title!.trim(),
                                    content:
                                        (filled.threadContent?.trim().isEmpty ??
                                                true)
                                            ? 'No.${filled.mainPostId}'
                                            : filled.threadContent!.trim(),
                                    cookie: filled.threadUserHash?.trim() ?? '',
                                    time: filled.threadPostTime ??
                                        filled.postedAt,
                                    isAdmin: filled.threadIsAdmin ?? false,
                                    onTap: () {
                                      if (_selectionMode) {
                                        _toggleId(e.id);
                                        return;
                                      }
                                      final tid = filled.mainPostId;
                                      if (tid == null) return;
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (context) => ThreadPage(
                                            mainPostId: tid,
                                            title: filled.title,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                        ],
                      ],
                    ),
                  );
                  return _wrapSelectable(entry: e, child: body);
                },
              ),
            );
          }

          Widget buildReplyList() {
            if (replies.isEmpty) {
              return Center(
                child: Text(_searchQuery.isEmpty ? '（空）' : '未找到匹配记录'),
              );
            }

            Widget buildReplyLine(({PostHistoryEntry e, int index}) item) {
              final e = item.e;
              final storeIndex = item.index;
              final tid = e.mainPostId;
              final target = e.replyPostId;
              final cs = Theme.of(context).colorScheme;
              final settings = context.watch<SettingsController>();
              final meta = Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: cs.onSurfaceVariant);

              final previewStyle = TextStyle(
                fontSize: settings.contentFontSize,
                height: settings.contentLineHeight,
                fontWeight: settings.contentFontWeight,
                fontFamily: settings.contentFontFamily,
                fontFamilyFallback: settings.fontFamilyFallback,
              );

              String fmtTime(DateTime dt) {
                final y = dt.year.toString().padLeft(4, '0');
                final m = dt.month.toString().padLeft(2, '0');
                final d = dt.day.toString().padLeft(2, '0');
                final hh = dt.hour.toString().padLeft(2, '0');
                final mm = dt.minute.toString().padLeft(2, '0');
                final ss = dt.second.toString().padLeft(2, '0');
                return '$y-$m-$d $hh:$mm:$ss';
              }

              final body = InkWell(
                onTap: () {
                  if (_selectionMode) {
                    _toggleId(e.id);
                    return;
                  }
                  if (tid == null) return;
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => ThreadPage(
                        mainPostId: tid,
                        title: e.title,
                        flashPostId: target,
                        initialPage: e.replyPage,
                      ),
                    ),
                  );
                },
                onSecondaryTap: _selectionMode
                    ? null
                    : () {
                        // ignore: discarded_futures
                        _confirmRemoveAt(storeIndex, e);
                      },
                onLongPress: _selectionMode
                    ? null
                    : () {
                        // ignore: discarded_futures
                        _confirmRemoveAt(storeIndex, e);
                      },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          style: meta,
                          children: [
                            TextSpan(
                              text: '回复',
                              style: meta?.copyWith(
                                color: cs.error,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const TextSpan(text: '  '),
                            TextSpan(
                              text: fmtTime(e.postedAt.toLocal()),
                            ),
                            if (target != null) ...[
                              const TextSpan(text: '  '),
                              TextSpan(
                                text: 'No.$target',
                                style: meta?.copyWith(color: cs.primary),
                              ),
                            ],
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        normalizeForListPreview(e.content.trim()),
                        maxLines: settings.previewMaxLines,
                        overflow: TextOverflow.ellipsis,
                        style: previewStyle,
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (e.threadThumbImageUrl != null &&
                                e.threadThumbImageUrl!.trim().isNotEmpty) ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: CdnFallbackCachedNetworkImage(
                                  imageUrl: e.threadThumbImageUrl!,
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.cover,
                                  placeholder: (context, url) => Container(
                                    width: 48,
                                    height: 48,
                                    color: cs.surfaceContainerHighest,
                                    alignment: Alignment.center,
                                    child: const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    ),
                                  ),
                                  errorWidget: (context, url, error) =>
                                      Container(
                                    width: 48,
                                    height: 48,
                                    color: cs.surfaceContainerHighest,
                                    child: const Icon(
                                        Icons.broken_image_outlined,
                                        size: 20),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text.rich(
                                    TextSpan(
                                      style: meta,
                                      children: [
                                        TextSpan(
                                          text: (e.threadUserHash
                                                          ?.trim()
                                                          .isNotEmpty ==
                                                      true)
                                              ? e.threadUserHash!.trim()
                                              : '无名氏',
                                          style: meta?.copyWith(
                                            color: (e.threadIsAdmin ?? false)
                                                ? cs.error
                                                : cs.primary,
                                            fontWeight:
                                                (e.threadIsAdmin ?? false)
                                                    ? FontWeight.w700
                                                    : null,
                                          ),
                                        ),
                                        if (e.threadPostTime != null) ...[
                                          const TextSpan(text: '  '),
                                          TextSpan(
                                              text: fmtTime(e.threadPostTime!
                                                  .toLocal())),
                                        ],
                                        if (tid != null) ...[
                                          const TextSpan(text: '  '),
                                          TextSpan(
                                            text: 'No.$tid',
                                            style: meta?.copyWith(
                                                color: cs.primary),
                                          ),
                                        ],
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    normalizeForListPreview(
                                        e.threadContent?.trim() ?? '（无内容）'),
                                    maxLines: settings.previewMaxLines,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.merge(previewStyle),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
              return _wrapSelectable(entry: e, child: body);
            }

            return ExcludeSemantics(
              child: SmoothListView.separated(
                controller: _replyScrollController,
                addSemanticIndexes: false,
                itemCount: replies.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, i) => buildReplyLine(replies[i]),
              ),
            );
          }

          return TabBarView(
            controller: _tabController,
            children: [
              buildThreadList(newThreads),
              buildReplyList(),
            ],
          );
        },
      ),
    );
  }
}
