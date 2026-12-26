import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:xdnmb_api/xdnmb_api.dart' as api;

import '../../app/app_state.dart';
import '../../data/subscription_store.dart';
import 'package:smooth_list_view/smooth_list_view.dart';
import '../widgets/thread_list_item.dart';
import 'thread_page.dart';

final class SubscriptionPage extends StatefulWidget {
  const SubscriptionPage({super.key});

  @override
  State<SubscriptionPage> createState() => _SubscriptionPageState();
}

final class _SubscriptionPageState extends State<SubscriptionPage> {
  final _store = const SubscriptionStore();

  final _feedIdCtrl = TextEditingController();
  String? _loadedFeedId;

  bool _loading = false;
  Object? _error;
  List<api.Feed> _items = const [];
  int _page = 1;
  bool _hasMore = true;

  final ScrollController _scrollController = ScrollController();
  bool _loadingMore = false;
  final Set<int> _seenIds = <int>{};

  bool _selectionMode = false;
  final ValueNotifier<Set<int>> _selectedIds = ValueNotifier<Set<int>>({});
  bool _dragSelecting = false;
  Offset? _mouseLocalPosition;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _scrollController.addListener(_onScrollDuringDrag);
    // ignore: discarded_futures
    Future.microtask(_init);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_loading || _loadingMore || !_hasMore) return;

    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 320) {
      // ignore: discarded_futures
      _loadMore();
    }
  }

  Future<void> _init() async {
    final id = await _store.readFeedId();
    if (!mounted) return;
    setState(() {
      _loadedFeedId = id;
      _feedIdCtrl.text = id;
    });
    await _refresh();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScrollDuringDrag);
    _selectedIds.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _feedIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveFeedId() async {
    await _store.writeFeedId(_feedIdCtrl.text);
    final id = await _store.readFeedId();
    if (!mounted) return;
    setState(() => _loadedFeedId = id);
    await _refresh();
  }

  Future<void> _refresh() async {
    final id = await _store.readFeedId();
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _page = 1;
      _hasMore = true;
      _items = const [];
    });

    _seenIds.clear();

    try {
      final repo = context.read<AppState>().repo;
      final data = await repo.getFeed(id, page: 1);
      if (!mounted) return;

      final unique = <api.Feed>[];
      for (final f in data) {
        if (_seenIds.add(f.id)) unique.add(f);
      }
      setState(() {
        _items = unique;
        _loading = false;
        _hasMore = data.isNotEmpty;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final id = await _store.readFeedId();
    if (!mounted) return;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final repo = context.read<AppState>().repo;
      final nextPage = _page + 1;
      final data = await repo.getFeed(id, page: nextPage);
      if (!mounted) return;

      final unique = <api.Feed>[];
      for (final f in data) {
        if (_seenIds.add(f.id)) unique.add(f);
      }
      setState(() {
        _page = nextPage;
        _items = [..._items, ...unique];
        _hasMore = data.isNotEmpty;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loadingMore = false;
      });
    }
  }

  Future<void> _confirmUnsubscribe(api.Feed f) async {
    final title = f.title.trim().isEmpty || f.title == '无标题'
        ? null
        : f.title.trim();

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('取消订阅？'),
        content: Text('将从订阅流移除：${title ?? 'No.${f.id}'}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('不取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('取消订阅'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final feedId = await _store.readFeedId();
    if (!mounted) return;
    try {
      final repo = context.read<AppState>().repo;
      await repo.deleteFeed(feedId, f.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已取消订阅：No.${f.id}（ID=$feedId）')),
      );
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('取消订阅失败：$e')));
    }
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) {
        _selectedIds.value = {};
        _dragSelecting = false;
      }
    });
  }

  void _toggleSelectAll() {
    final allIds = _items.map((f) => f.id).toSet();
    if (_selectedIds.value.length == _items.length) {
      _selectedIds.value = {};
    } else {
      _selectedIds.value = allIds;
    }
  }

  void _toggleInvertSelection() {
    final allIds = _items.map((f) => f.id).toSet();
    _selectedIds.value = allIds.difference(_selectedIds.value);
  }

  Future<void> _batchUnsubscribe() async {
    if (_selectedIds.value.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('批量取消订阅'),
        content: Text('确定取消订阅选中的 ${_selectedIds.value.length} 个串吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('不取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('取消订阅'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final feedId = await _store.readFeedId();
    if (!mounted) return;
    final repo = context.read<AppState>().repo;
    int successCount = 0;
    int failCount = 0;

    for (final id in _selectedIds.value) {
      try {
        await repo.deleteFeed(feedId, id);
        successCount++;
      } catch (_) {
        failCount++;
      }
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          failCount == 0
              ? '已取消订阅 $successCount 个串'
              : '已取消 $successCount 个，失败 $failCount 个',
        ),
      ),
    );

    _selectedIds.value = {};
    setState(() => _selectionMode = false);
    await _refresh();
  }

  void _onItemTap(api.Feed f) {
    if (_selectionMode) {
      final current = Set<int>.from(_selectedIds.value);
      if (current.contains(f.id)) {
        current.remove(f.id);
      } else {
        current.add(f.id);
      }
      _selectedIds.value = current;
    } else {
      final title =
          f.title.trim().isEmpty || f.title == '无标题' ? null : f.title.trim();
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) =>
              ThreadPage(mainPostId: f.id, title: title),
        ),
      );
    }
  }

  void _onItemPointerDown(api.Feed f) {
    if (!_selectionMode) return;
    _dragSelecting = true;
  }

  void _onItemPointerMove(api.Feed f) {
    if (!_selectionMode || !_dragSelecting) return;
    final current = Set<int>.from(_selectedIds.value);
    current.add(f.id);
    _selectedIds.value = current;
  }

  void _onItemPointerUp() {
    _dragSelecting = false;
  }

  void _onScrollDuringDrag() {
    if (!_dragSelecting || _mouseLocalPosition == null) return;
    _selectItemAtPosition(_mouseLocalPosition!);
  }

  void _selectItemAtPosition(Offset localPos) {
    if (_items.isEmpty || !_scrollController.hasClients) return;
    final scrollOffset = _scrollController.position.pixels;
    const itemHeight = 80.0;
    final targetY = localPos.dy + scrollOffset;
    final estimatedIndex = (targetY / itemHeight).floor();
    if (estimatedIndex >= 0 && estimatedIndex < _items.length) {
      final id = _items[estimatedIndex].id;
      final current = Set<int>.from(_selectedIds.value);
      current.add(id);
      _selectedIds.value = current;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: _selectionMode
            ? ValueListenableBuilder<Set<int>>(
                valueListenable: _selectedIds,
                builder: (context, selectedIds, child) {
                  return Text('已选中 ${selectedIds.length} 项');
                },
              )
            : const Text('订阅'),
        leading: _selectionMode
            ? IconButton(
                tooltip: '退出多选',
                onPressed: _toggleSelectionMode,
                icon: const Icon(Icons.close),
              )
            : null,
        actions: _selectionMode
            ? [
                IconButton(
                  tooltip: '全选',
                  onPressed: _toggleSelectAll,
                  icon: const Icon(Icons.select_all),
                ),
                IconButton(
                  tooltip: '反选',
                  onPressed: _toggleInvertSelection,
                  icon: const Icon(Icons.flip),
                ),
                ValueListenableBuilder<Set<int>>(
                  valueListenable: _selectedIds,
                  builder: (context, selectedIds, child) {
                    return IconButton(
                      tooltip: '取消订阅选中',
                      onPressed: selectedIds.isEmpty ? null : _batchUnsubscribe,
                      icon: const Icon(Icons.delete),
                    );
                  },
                ),
              ]
            : [
                IconButton(
                  tooltip: '多选',
                  onPressed: _toggleSelectionMode,
                  icon: const Icon(Icons.checklist),
                ),
                IconButton(
                  tooltip: '刷新',
                  onPressed: _loading ? null : _refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _feedIdCtrl,
                    decoration: InputDecoration(
                      labelText: '订阅ID（uuid）',
                      hintText: SubscriptionStore.defaultFeedId,
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _saveFeedId(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _loading ? null : _saveFeedId,
                  child: const Text('保存'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: _error != null
                  ? SmoothListView(
                      duration: const Duration(milliseconds: 350),
                      controller: _scrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('加载失败：$_error'),
                                const SizedBox(height: 12),
                                FilledButton(
                                  onPressed: _loading ? null : _refresh,
                                  child: const Text('重试'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    )
                  : MouseRegion(
                      onHover: (event) {
                        _mouseLocalPosition = event.localPosition;
                      },
                      child: Listener(
                        onPointerUp: (_) => _onItemPointerUp(),
                        onPointerCancel: (_) => _onItemPointerUp(),
                        child: SmoothListView.separated(
                          duration: const Duration(milliseconds: 350),
                          controller: _scrollController,
                          physics: const AlwaysScrollableScrollPhysics(),
                          itemCount: _items.length + 1,
                          separatorBuilder: (context, index) =>
                              const Divider(height: 1),
                          itemBuilder: (context, index) {
                            if (index == _items.length) {
                            final isLoading = _loading || _loadingMore;
                            if (_items.isEmpty) {
                              return Padding(
                                padding: const EdgeInsets.all(16),
                                child: Center(
                                  child: Text(
                                    isLoading ? '加载中…' : '（空）',
                                    style: TextStyle(
                                        color: cs.onSurfaceVariant),
                                  ),
                                ),
                              );
                            }

                            if (!_hasMore) {
                              return Padding(
                                padding: const EdgeInsets.all(16),
                                child: Center(
                                  child: Text(
                                    '没有更多了',
                                    style: TextStyle(
                                        color: cs.onSurfaceVariant),
                                  ),
                                ),
                              );
                            }

                            return Padding(
                              padding: const EdgeInsets.all(16),
                              child: Center(
                                child: FilledButton.tonal(
                                  onPressed: isLoading ? null : _loadMore,
                                  child: Text(
                                      isLoading ? '加载中…' : '点击加载更多'),
                                ),
                              ),
                            );
                          }

                          final f = _items[index];
                          final title = f.title.trim().isEmpty ||
                                  f.title == '无标题'
                              ? null
                              : f.title.trim();
                          final thumbUrl = f.thumbImageUrl;

                          Widget item = ThreadListItem(
                            thumbUrl: thumbUrl,
                            isSage: f.isSage,
                            title: title,
                            content: f.content,
                            cookie: f.userHash,
                            time: f.postTime,
                            isAdmin: f.isAdmin,
                          );

                          if (_selectionMode) {
                            item = Row(
                              children: [
                                ValueListenableBuilder<Set<int>>(
                                  valueListenable: _selectedIds,
                                  builder: (context, selectedIds, child) {
                                    return Checkbox(
                                      value: selectedIds.contains(f.id),
                                      onChanged: (_) => _onItemTap(f),
                                    );
                                  },
                                ),
                                Expanded(child: item),
                              ],
                            );
                          }

                          return Listener(
                            onPointerDown: (_) => _onItemPointerDown(f),
                            onPointerMove: (_) => _onItemPointerMove(f),
                            child: InkWell(
                              onTap: () => _onItemTap(f),
                              onSecondaryTap: _selectionMode
                                  ? null
                                  : () {
                                      _confirmUnsubscribe(f);
                                    },
                              child: item,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
            ),
          ],
        ),
      bottomNavigationBar: _loadedFeedId == null
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Text(
                '当前订阅ID：${_loadedFeedId!}',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            ),
    );
  }
}
