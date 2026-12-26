import 'package:flutter/material.dart';

import '../../data/history_store.dart';
import '../widgets/smooth_scroll.dart';
import '../widgets/thread_list_item.dart';
import 'thread_page.dart';

final class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

final class _HistoryPageState extends State<HistoryPage> {
  final _store = HistoryStore();
  late Future<List<HistoryEntry>> _future;
  final _scrollController = SmoothScrollController();

  bool _selectionMode = false;
  final ValueNotifier<Set<int>> _selectedIds = ValueNotifier<Set<int>>({});
  bool _dragSelecting = false;

  Future<void> _confirmRemove(HistoryEntry e) async {
    final title = (e.title == null || e.title!.trim().isEmpty)
        ? null
        : e.title!.trim();

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除历史？'),
        content: Text('将移除：${title ?? 'No.${e.threadId}'}'),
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
    await _store.remove(e.threadId);
    if (!mounted) return;
    _reload();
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

  void _toggleSelectAll(List<HistoryEntry> items) {
    final allIds = items.map((e) => e.threadId).toSet();
    if (_selectedIds.value.length == items.length) {
      _selectedIds.value = {};
    } else {
      _selectedIds.value = allIds;
    }
  }

  void _toggleInvertSelection(List<HistoryEntry> items) {
    final allIds = items.map((e) => e.threadId).toSet();
    _selectedIds.value = allIds.difference(_selectedIds.value);
  }

  Future<void> _batchRemove() async {
    if (_selectedIds.value.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('批量删除历史'),
        content: Text('确定删除选中的 ${_selectedIds.value.length} 条记录吗？'),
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
    await _store.removeMany(_selectedIds.value.toList());
    if (!mounted) return;
    _selectedIds.value = {};
    setState(() => _selectionMode = false);
    _reload();
  }

  void _onItemTap(HistoryEntry e) {
    if (_selectionMode) {
      final current = Set<int>.from(_selectedIds.value);
      if (current.contains(e.threadId)) {
        current.remove(e.threadId);
      } else {
        current.add(e.threadId);
      }
      _selectedIds.value = current;
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) =>
              ThreadPage(mainPostId: e.threadId, title: e.title),
        ),
      );
    }
  }

  void _onItemPointerDown(HistoryEntry e) {
    if (!_selectionMode) return;
    _dragSelecting = true;
  }

  void _onItemPointerMove(HistoryEntry e) {
    if (!_selectionMode || !_dragSelecting) return;
    final current = Set<int>.from(_selectedIds.value);
    current.add(e.threadId);
    _selectedIds.value = current;
  }

  void _onItemPointerUp() {
    _dragSelecting = false;
  }

  @override
  void initState() {
    super.initState();
    _future = _store.readAll();
  }

  void _reload() {
    setState(() => _future = _store.readAll());
  }

  @override
  void dispose() {
    _selectedIds.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _selectionMode
            ? ValueListenableBuilder<Set<int>>(
                valueListenable: _selectedIds,
                builder: (context, selectedIds, child) {
                  return Text('已选中 ${selectedIds.length} 项');
                },
              )
            : const Text('历史'),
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
                  onPressed: () async {
                    final items = await _future;
                    if (!mounted) return;
                    _toggleSelectAll(items);
                  },
                  icon: const Icon(Icons.select_all),
                ),
                IconButton(
                  tooltip: '反选',
                  onPressed: () async {
                    final items = await _future;
                    if (!mounted) return;
                    _toggleInvertSelection(items);
                  },
                  icon: const Icon(Icons.flip),
                ),
                ValueListenableBuilder<Set<int>>(
                  valueListenable: _selectedIds,
                  builder: (context, selectedIds, child) {
                    return IconButton(
                      tooltip: '删除选中',
                      onPressed:
                          selectedIds.isEmpty ? null : _batchRemove,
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
                  onPressed: _reload,
                  icon: const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: '清空',
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('清空浏览历史？'),
                        content: const Text('将删除全部浏览历史记录，无法恢复。'),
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
      body: FutureBuilder<List<HistoryEntry>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text('加载失败：${snap.error}'));
          }
          final items = snap.data ?? const [];
          if (items.isEmpty) {
            return const Center(child: Text('（空）'));
          }
          return ExcludeSemantics(
            child: Listener(
              onPointerUp: (_) => _onItemPointerUp(),
              onPointerCancel: (_) => _onItemPointerUp(),
              child: SmoothListView.separated(
                controller: _scrollController,
                addSemanticIndexes: false,
                itemCount: items.length,
              separatorBuilder: (context, index) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final e = items[index];
                final rawTitle = e.title?.trim() ?? '';
                final title = rawTitle.isEmpty || rawTitle == '无标题'
                    ? null
                    : rawTitle;

                Widget item = ThreadListItem(
                  thumbUrl: e.thumbImageUrl,
                  title: title,
                  content: (e.content == null || e.content!.trim().isEmpty)
                      ? 'No.${e.threadId}'
                      : e.content!.trim(),
                  cookie: e.userHash?.trim() ?? '',
                  time: e.postTime ?? e.visitedAt,
                  isAdmin: e.isAdmin ?? false,
                );

                if (_selectionMode) {
                  item = Row(
                    children: [
                      ValueListenableBuilder<Set<int>>(
                        valueListenable: _selectedIds,
                        builder: (context, selectedIds, child) {
                          return Checkbox(
                            value: selectedIds.contains(e.threadId),
                            onChanged: (_) => _onItemTap(e),
                          );
                        },
                      ),
                      Expanded(child: item),
                    ],
                  );
                }

                return Listener(
                  onPointerDown: (_) => _onItemPointerDown(e),
                  onPointerMove: (_) => _onItemPointerMove(e),
                  child: InkWell(
                    onTap: () => _onItemTap(e),
                    onSecondaryTap: _selectionMode
                        ? null
                        : () {
                            _confirmRemove(e);
                          },
                    child: item,
                  ),
                );
              },
            ),
            ),
          );
        },
      ),
    );
  }
}
