import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:xdnmb_api/xdnmb_api.dart' as api;

import '../../app/app_state.dart';
import '../../app/composer_controller.dart';
import '../../app/cookie_controller.dart';
import '../../app/settings_controller.dart';
import 'thread_page.dart';
import 'start_page.dart';
import 'history_page.dart';
import 'my_posts_page.dart';
import 'subscription_page.dart';
import 'user_manage_page.dart';
import 'settings_shell_page.dart';
import 'settings/shortcut_settings_page.dart';
import '../../data/app_version.dart';
import '../../data/history_store.dart';
import '../../data/local_prefs.dart';
import '../../data/update_service.dart';
import '../../data/common_forums_store.dart';
import '../../data/perf_log.dart';
import '../widgets/home_sidebar.dart';
import '../widgets/post_content.dart';
import '../widgets/thread_list_item.dart';
import '../widgets/smooth_scroll.dart';
import '../widgets/composer_panel.dart';
import '../widgets/resizable_divider.dart';
import '../widgets/update_changelog_dialog.dart';

final class _HomeRefreshIntent extends Intent {
  const _HomeRefreshIntent();
}

final class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

final class _HomePageState extends State<HomePage> {
  api.ForumList? _forumList;
  Object? _error;
  bool _loading = true;

  int? _selectedForumId;
  String? _selectedForumName;
  bool _selectedIsTimeline = false;

  int _sectionIndex = 0; // 0=start, 1=forum, 2=sub, 3=history, 4=myPosts, 5=user
  bool _sidebarExpanded = true;
  double _sidebarWidth = 300;

  // paging
  int _page = 1;
  bool _loadingPage = false;
  bool _hasMore = true;
  final List<api.ForumThread> _threads = [];
  final SmoothScrollController _scrollController = SmoothScrollController();
  final SmoothScrollController _sidebarScrollController =
      SmoothScrollController();

  bool _announcementChecked = false;
  bool _updateChangelogChecked = false;

  // Random cover (homepage hero)
  Uri? _randomCoverUrl;
  bool _randomCoverLoading = false;
  Object? _randomCoverError;
  int _randomCoverNonce = 0;

  // Request generation tokens to ignore stale results when user taps refresh
  // repeatedly. Prevents concurrent request races & heavy rebuild storms.
  int _forumListReqGen = 0;
  int _threadsReqGen = 0;
  int _randomCoverReqGen = 0;

  final _historyStore = HistoryStore();
  final _commonForumsStore = CommonForumsStore();

  Timer? _refreshTimeoutTimer;
  ScaffoldMessengerState? _scaffoldMessenger;

  // In-memory cache for fast sidebar rendering.
  final Set<int> _commonForumIds = <int>{};

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadForumList());
    WidgetsBinding.instance.addPostFrameCallback((_) => _runStartupDialogs());
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshRandomCover());

    // Load saved sidebar width from settings.
    final savedWidth = context.read<SettingsController>().sidebarWidth;
    if (savedWidth != null) {
      _sidebarWidth = savedWidth.clamp(160.0, 600.0);
    }

    // Listen for refresh signal from sub-window composer.
    final composer = context.read<ComposerController>();
    composer.refreshSignal.addListener(_onRefreshSignal);

    // Auto check update (Windows only, at most once per day).
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoCheckUpdate());
  }

  Future<void> _autoCheckUpdate() async {
    if (!Platform.isWindows) return;
    final settings = context.read<SettingsController>();
    if (!settings.autoCheckUpdate) return;

    final last = settings.lastUpdateCheckAt;
    final now = DateTime.now();
    if (last != null && now.difference(last) < const Duration(days: 1)) {
      return;
    }

    final service = UpdateService();
    final UpdateInfo? info;
    try {
      info = await service.checkForUpdate();
    } finally {
      service.dispose();
    }
    if (!mounted) return;

    await settings.setLastUpdateCheckAt(now);
    if (!mounted) return;

    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (info != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('发现新版本 ${info.displayVersion}，请前往设置更新'),
          action: SnackBarAction(
            label: '前往',
            onPressed: () {
              nav.push(
                MaterialPageRoute(builder: (_) => const SettingsShellPage()),
              );
            },
          ),
          duration: const Duration(seconds: 10),
        ),
      );
    }
  }

  Future<void> _refreshRandomCover() async {
    if (_randomCoverLoading) return;

  final perf = PerfLog.stage('home.randomCover');
  perf.check('start');

  final myGen = ++_randomCoverReqGen;
    setState(() {
      _randomCoverLoading = true;
      _randomCoverError = null;
    });

  try {
      final repo = context.read<AppState>().repo;
      perf.check('request.start');
      final url = await repo.getRandomCoverUrl();
      perf.check('request.end');
      if (!mounted) return;
  if (myGen != _randomCoverReqGen) return;
      setState(() {
        _randomCoverUrl = url;
    _randomCoverNonce++;
        _randomCoverLoading = false;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        perf.end('firstFrame');
      });
    } on HandshakeException catch (e) {
      // Common on Windows with some networks/proxy/AV. Treat as optional.
      if (!mounted) return;
      if (myGen != _randomCoverReqGen) return;
      perf.end('skip.handshake', {'err': e.toString()});
      setState(() {
        _randomCoverError = e;
        _randomCoverLoading = false;
      });
    } on SocketException catch (e) {
      if (!mounted) return;
      if (myGen != _randomCoverReqGen) return;
      perf.end('skip.socket', {'err': e.toString()});
      setState(() {
        _randomCoverError = e;
        _randomCoverLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
  if (myGen != _randomCoverReqGen) return;
      perf.end('error', {'err': e.toString()});
      setState(() {
        _randomCoverError = e;
        _randomCoverLoading = false;
      });
    }
  }

  Future<void> _refreshCurrentSection() async {
    _refreshTimeoutTimer?.cancel();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('正在刷新…'),
          duration: Duration(days: 1),
        ),
      );
    }

    _refreshTimeoutTimer = Timer(
      const Duration(seconds: 10),
      () {
        if (!mounted) return;
        setState(() => _loadingPage = false);
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('刷新超时，请检查网络连接'),
            duration: Duration(seconds: 2),
          ),
        );
      },
    );

    try {
      // Always best-effort refresh the random cover.
      // ignore: discarded_futures
      _refreshRandomCover();

      bool success;
      // 0=start, 1=forum, 2=sub, 3=history, 4=myPosts, 5=user
      if (_sectionIndex == 1) {
        success = await _refreshThreads();
        if (success && _scrollController.hasClients) {
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      } else {
        success = await _loadForumList();
        if (!success && mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('刷新失败'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      }

      _refreshTimeoutTimer?.cancel();
      _refreshTimeoutTimer = null;

      if (mounted && success) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('刷新完成'),
            duration: Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      _refreshTimeoutTimer?.cancel();
      _refreshTimeoutTimer = null;
      // _loadPage 内部已显示错误 Toast
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scaffoldMessenger ??= ScaffoldMessenger.of(context);
  }

  @override
  void dispose() {
    _refreshTimeoutTimer?.cancel();
    _scaffoldMessenger?.clearSnackBars();

    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _sidebarScrollController.dispose();
    final composer = context.read<ComposerController>();
    composer.refreshSignal.removeListener(_onRefreshSignal);
    super.dispose();
  }

  void _onRefreshSignal() {
    if (_selectedForumId != null) {
      _loadPage(1, forceRefresh: true);
    }
  }

  void _onScroll() {
    if (!_hasMore || _loadingPage) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 240) {
      _loadNextPage();
    }
  }

  Future<bool> _loadForumList() async {
  final myGen = ++_forumListReqGen;
  final perf = PerfLog.stage('home.forumList');
  perf.check('start');
    setState(() {
      _loading = true;
      _error = null;
    });

  perf.check('setState.loading');

    final app = context.read<AppState>();
    try {
  perf.check('request.forums.start');
      final list = await app.repo.getForumList();
  perf.check('request.forums.end');

  if (!mounted) return true;
  if (myGen != _forumListReqGen) return true;

      // getForumList() 里 id<0 的时间线条目通常只有一个（例如 -1: "时间线"），
      // 真正的子时间线（综合线/创作线/...）需要从 getTimelineList() 单独获取。
      List<api.Timeline>? timelines = list.timelineList;
      try {
  perf.check('request.timelines.start');
        timelines = await app.repo.getTimelineList();
  perf.check('request.timelines.end');
      } catch (_) {
        // ignore; fallback to list.timelineList
  perf.check('request.timelines.err');
      }

  if (!mounted) return true;
  if (myGen != _forumListReqGen) return true;

      final mergedList = api.ForumList(list.forumGroupList, list.forumList, timelines);
      setState(() {
        _forumList = mergedList;
        _loading = false;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        perf.end(
          'firstFrame',
          {
            'forums': mergedList.forumList.length,
            'timelines': mergedList.timelineList?.length,
          },
        );
      });

  // ignore: discarded_futures
  _loadCommonForums();

      // auto select first forum
      if (_selectedForumId == null && list.forumList.isNotEmpty) {
        await _selectForum(list.forumList.first);
      }

      return true;
    } catch (e) {
  if (!mounted) return false;
  if (myGen != _forumListReqGen) return false;
  perf.end('error', {'err': e.toString()});
      setState(() {
        _error = e;
        _loading = false;
      });
      return false;
    }
  }

  Future<void> _loadCommonForums() async {
    try {
      final all = await _commonForumsStore.readAll();
      if (!mounted) return;
      setState(() {
        _commonForumIds
          ..clear()
          ..addAll(all.map((e) => e.forumId));
      });
    } catch (_) {
      // ignore
    }
  }

  Future<void> _toggleCommonForum(api.Forum forum) async {
    final isCommon = _commonForumIds.contains(forum.id);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isCommon ? '移除常用' : '加入常用'),
        content: Text(
          isCommon
              ? '确定将“${normalizeForumLabel(forum.showName)}”从常用中移除吗？'
              : '确定将“${normalizeForumLabel(forum.showName)}”加入常用吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    if (isCommon) {
      await _commonForumsStore.remove(forum.id);
    } else {
      await _commonForumsStore.add(
        forumId: forum.id,
        showName: forum.showName,
      );
    }
    await _loadCommonForums();
  }

  Future<void> _selectForum(api.Forum forum) async {
    setState(() {
      _selectedForumId = forum.id;
      _selectedForumName = normalizeForumLabel(forum.showName);
      _selectedIsTimeline = forum.forumGroupId == -1;
      _page = 1;
      _threads.clear();
      _hasMore = true;
      _loadingPage = false;
    });
    await _loadPage(1);
  }

  Future<bool> _loadPage(int page, {bool forceRefresh = false}) async {
    final app = context.read<AppState>();
    final forumId = _selectedForumId;
    if (forumId == null) return false;

    final perf = PerfLog.stage('home.threadList');
    perf.check(
      'start',
      fields: {
        'forumId': forumId,
        'page': page,
        'force': forceRefresh,
        'timeline': _selectedIsTimeline,
      },
    );

  final myGen = ++_threadsReqGen;

    setState(() {
      _loadingPage = true;
    });
    perf.check('setState.loading');

    try {
      perf.check('request.start');
      final items = _selectedIsTimeline
          ? await app.repo
              .getTimelinePage(forumId, page, forceRefresh: forceRefresh)
          : await app.repo
              .getForumPage(forumId, page, forceRefresh: forceRefresh);
      perf.check('request.end', fields: {'items': items.length});
  if (!mounted) return true;
  if (myGen != _threadsReqGen) return true;

  setState(() {
        if (page == 1) {
          _threads
            ..clear()
            ..addAll(items);
        } else {
          _threads.addAll(items);
        }
        _page = page;
        _hasMore = items.isNotEmpty; // conservative
        _loadingPage = false;
      });

      // ---- Adjacent page prefetch (best-effort) ----
      // 策略与 ThreadPage 一致：保留最近 5 页窗口 + 预取下一页。
      if (mounted) {
        final keepMin = (page - 4).clamp(1, page);
        final keepMax = page + 1;
        if (_selectedIsTimeline) {
          // ignore: discarded-futures
          app.repo.prefetchTimelineAdjacentPages(
            timelineId: forumId,
            currentPage: page,
            backward: 0,
            forward: _hasMore ? 1 : 0,
            keepMinPage: keepMin,
            keepMaxPage: keepMax,
          );
        } else {
          // ignore: discarded-futures
          app.repo.prefetchForumAdjacentPages(
            forumId: forumId,
            currentPage: page,
            backward: 0,
            forward: _hasMore ? 1 : 0,
            keepMinPage: keepMin,
            keepMaxPage: keepMax,
          );
        }
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        perf.end('firstFrame', {'threads': _threads.length, 'hasMore': _hasMore});
      });

      return true;
    } catch (e) {
  if (!mounted) return false;
  if (myGen != _threadsReqGen) return false;

      perf.end('error', {'err': e.toString()});

  setState(() {
        _loadingPage = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('加载失败：$e')));
      }
      return false;
    }
  }

  Future<void> _loadNextPage() async {
    if (!_hasMore) return;
    await _loadPage(_page + 1);
  }

  Future<bool> _refreshThreads() async {
    return _loadPage(1, forceRefresh: true);
  }

  // 主页不提供跳页：跳页仅在串内（ThreadPage）保留。

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final shortcuts = <ShortcutActivator, Intent>{};
    final refreshShortcut = parseShortcutActivator(
      settings.shortcuts['refresh'] ?? 'Control+R',
    );
    if (refreshShortcut != null) {
      shortcuts[refreshShortcut] = const _HomeRefreshIntent();
    }

    return Shortcuts(
      shortcuts: shortcuts,
      child: Actions(
        actions: {
          _HomeRefreshIntent: CallbackAction<_HomeRefreshIntent>(
            onInvoke: (_) {
              _refreshCurrentSection();
              return null;
            },
          ),
        },
        child: Scaffold(
      appBar: AppBar(
        title: Text(
          'xdnmb（${_selectedForumName ?? '未选择'}）',
          style: TextStyle(fontFamilyFallback: settings.uiFontFallback),
        ),
        actions: [
          IconButton(
            tooltip: '刷新页面',
            onPressed: _refreshCurrentSection,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: '设置',
            onPressed: () {
              _scaffoldMessenger?.clearSnackBars();
              Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const SettingsShellPage()),
              );
            },
            icon: const Icon(Icons.settings_outlined),
          ),
          IconButton(
            tooltip: '用户',
            onPressed: () {
                          _scaffoldMessenger?.clearSnackBars();
                          setState(() => _sectionIndex = 5);
                        },
            icon: Icon(
              context.watch<CookieController>().hasCookie
                  ? Icons.verified_user_outlined
                  : Icons.person_outline,
            ),
          ),
          IconButton(
            tooltip: '岛规',
            onPressed: _openIslandRulesThread,
            icon: const Icon(Icons.rule_folder_outlined),
          ),
          IconButton(
            tooltip: '版规',
            onPressed: _selectedForumId == null ? null : _showForumRules,
            icon: const Icon(Icons.rule_outlined),
          ),
        ],
      ),
      floatingActionButton: Builder(
        builder: (context) {
          final composer = context.watch<ComposerController>();
          // Hide FAB whenever any composer is open (embedded panel or
          // detached sub-window) to avoid duplicate editing areas.
          if (composer.isOpen || composer.activeWindowId != null) {
            // Best-effort alive check for detached windows that may have
            // closed without sending the windowClosed message.
            if (!composer.isOpen && composer.activeWindowId != null) {
              // ignore: discarded_futures
              composer.checkWindowAlive();
            }
            return const SizedBox.shrink();
          }

          return (_sectionIndex == 1 &&
                  _selectedForumId != null &&
                  _selectedIsTimeline == false)
              ? FloatingActionButton.extended(
                  onPressed: () {
                    final fid = _selectedForumId;
                    if (fid == null) return;
                    final cookieCtrl = context.read<CookieController>();
                    final composer = context.read<ComposerController>();
                    composer.openPanel(
                      ComposerArgs(
                        mode: ComposerMode.newThread,
                        forumId: fid,
                        forumName: _selectedForumName,
                      ),
                      defaultCookieSlotId: cookieCtrl.defaultPostSlotId,
                    );
                  },
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('发串'),
                )
              : const SizedBox.shrink();
        },
      ),
      body: _buildBody(settings),
        ),
      ),
    );
  }

  Widget _buildBody(SettingsController settings) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('加载失败：$_error'),
            const SizedBox(height: 12),
            FilledButton(onPressed: _loadForumList, child: const Text('重试')),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final composer = context.watch<ComposerController>();
        final showPanel = composer.isOpen && composer.displayMode == ComposerDisplayMode.panel;
        final maxPanelW = constraints.maxWidth * 0.55;
        final maxSidebarW = constraints.maxWidth * 0.45;

        return Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: _sidebarExpanded ? _sidebarWidth : 72,
              child: _buildLeftSidebar(settings),
            ),
            if (_sidebarExpanded)
              ResizableDivider(
                width: _sidebarWidth,
                minWidth: 160,
                maxWidth: maxSidebarW,
                inverted: true,
                onWidthChanged: (w) {
                  setState(() => _sidebarWidth = w);
                },
                onWidthChangeEnd: (w) {
                  // ignore: discarded_futures
                  context.read<SettingsController>().setSidebarWidth(w);
                },
              ),
            const VerticalDivider(width: 1),
            Expanded(child: _buildRightPane()),
            if (showPanel)
              ValueListenableBuilder<double>(
                valueListenable: composer.panelWidthNotifier,
                builder: (context, width, child) {
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ResizableDivider(
                        width: width,
                        minWidth: 320,
                        maxWidth: maxPanelW,
                        onWidthChanged: (w) => composer.setPanelWidth(w),
                        onWidthChangeEnd: (_) => composer.persistPanelWidth(),
                      ),
                      SizedBox(
                        width: width.clamp(320.0, maxPanelW),
                        child: child!,
                      ),
                    ],
                  );
                },
                child: ComposerPanel(
                  onSubmitSuccess: () async {
                    await _loadPage(1, forceRefresh: true);
                    if (_scrollController.hasClients) {
                      _scrollController.jumpTo(0);
                    }
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildLeftSidebar(SettingsController settings) {
    final list = _forumList;
    if (list == null) return const SizedBox.shrink();

    return HomeSidebar(
      forumList: list,
      settings: settings,
      scrollController: _sidebarScrollController,
      expanded: _sidebarExpanded,
      sectionIndex: _sectionIndex,
      selectedForumId: _selectedForumId,
      commonForumIds: _commonForumIds,
      onToggleExpanded: () {
        setState(() {
          if (_sidebarExpanded) {
            _sidebarExpanded = false;
          } else {
            _sidebarExpanded = true;
            final saved = context.read<SettingsController>().sidebarWidth;
            if (saved != null) {
              _sidebarWidth = saved.clamp(160.0, 600.0);
            }
          }
        });
      },
      onSelectSection: (index) {
        _scaffoldMessenger?.clearSnackBars();
        setState(() => _sectionIndex = index);
      },
      onSelectForum: (forum) async {
        _scaffoldMessenger?.clearSnackBars();
        setState(() => _sectionIndex = 1);
        await _selectForum(forum);
      },
      onToggleCommonForum: _toggleCommonForum,
    );
  }

  Future<void> _openIslandRulesThread() async {
    // 固定串：岛规 No.50000001
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const ThreadPage(mainPostId: 50000001),
      ),
    );
  }

  Future<void> _runStartupDialogs() async {
    await _maybeShowUpdateChangelogOnce();
    await _maybeShowAnnouncementOnce();
  }

  Future<void> _maybeShowUpdateChangelogOnce() async {
    if (_updateChangelogChecked) return;
    _updateChangelogChecked = true;
    if (!mounted) return;

    final settings = context.read<SettingsController>();
    final shouldShow = UpdateService.shouldShowUpdateChangelogDialog(
      recordedVersion: settings.lastUpdatedVersion,
      currentVersion: appVersionDisplay,
      dismissed: settings.updateChangelogDismissed,
    );
    if (!shouldShow) return;

    final dontShowAgain = await showUpdateChangelogDialog(
      context,
      version: settings.lastUpdatedVersion!,
      changelog: settings.lastUpdateChangelog,
    );
    if (dontShowAgain) {
      await settings.setUpdateChangelogDismissed(true);
    }
  }

  Future<void> _maybeShowAnnouncementOnce() async {
    if (_announcementChecked) return;
    _announcementChecked = true;
    if (!mounted) return;
  final prefs = context.read<LocalPrefs>();
  final app = context.read<AppState>();
  final nav = Navigator.of(context);

  final skip = await prefs.getSkipAnnouncement();
    if (skip) return;

    String content;
    try {
    final notice = await app.repo.getNotice();
      final raw = notice.content.trim().isEmpty ? '（空）' : notice.content;
      content = normalizeDialogHtml(raw);
    } catch (e) {
      // 公告失败不打扰用户；下次再试。
      return;
    }

    if (!mounted) return;
    final dontShowAgain = await showDialog<bool>(
      context: context,
      builder: (context) {
        var dontShowAgain = false;
        return StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: const Text('公告'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: PostContent(text: content, postId: 0),
                    ),
                  ),
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    value: dontShowAgain,
                    onChanged: (v) => setState(() => dontShowAgain = v ?? false),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('不再显示'),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('关闭'),
              ),
              FilledButton(
                onPressed: () => nav.pop(dontShowAgain),
                child: const Text('确定'),
              ),
            ],
          ),
        );
      },
    );

    if (dontShowAgain == true) {
      await prefs.setSkipAnnouncement(true);
    }
  }

  Future<void> _showForumRules() async {
    final forumId = _selectedForumId;
    final forumName = _selectedForumName;
    if (forumId == null) return;

    String content;
    try {
      // 网页版通常更完整
      final htmlForum = await context.read<AppState>().repo.getHtmlForumInfo(
            forumId,
          );
      content = normalizeDialogHtml(htmlForum.message);
    } catch (_) {
      // 回退：forumList 的 message（接口字段就是“版规/版块信息”）
      String? msg;
      final list = _forumList;
      if (list != null) {
        msg = list.forumList
            .where((f) => f.id == forumId)
            .map((f) => f.message)
            .cast<String?>()
            .firstWhere((m) => m != null, orElse: () => null);
      }
      content = (msg == null || msg.trim().isEmpty)
          ? '（无）'
          : normalizeDialogHtml(msg);
    }

  if (!mounted) return;

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('版规：${forumName ?? forumId}'),
        content: SingleChildScrollView(
          child: PostContent(text: content, postId: -forumId),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          )
        ],
      ),
    );
  }

  Widget _buildRightPane() {
    switch (_sectionIndex) {
      case 0:
  return _buildStartWithRandomCover();
      case 1:
        return _buildRightThreads();
      case 2:
        return const SubscriptionPage();
      case 3:
        return const HistoryPage();
      case 4:
        return const MyPostsPage();
      case 5:
        return const UserManagePage();
      default:
        return const StartPage();
    }
  }

  Widget _buildStartWithRandomCover() {
  // Start page with a single random cover under the title area.
    return LayoutBuilder(
      builder: (context, c) {
        return SmoothListView(
          padding: const EdgeInsets.all(12),
          children: [
            StartPage(
              randomCoverUrl: _randomCoverUrl,
              randomCoverLoading: _randomCoverLoading,
              randomCoverError: _randomCoverError?.toString(),
              randomCoverNonce: _randomCoverNonce,
            ),
          ],
        );
      },
    );
  }

  Widget _buildRightThreads() {
    if (_selectedForumId == null) {
      return const StartPage();
    }

    return RefreshIndicator(
      onRefresh: _refreshThreads,
      child: ExcludeSemantics(
        child: Scrollbar(
          controller: _scrollController,
          child: SmoothListView.separated(
            controller: _scrollController,
            addSemanticIndexes: false,
            cacheExtent: 800,
            itemCount: _threads.length + 1,
            separatorBuilder: (context, index) => const Divider(height: 1),
            itemBuilder: (context, index) {
              if (index == _threads.length) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: _loadingPage
                        ? const CircularProgressIndicator()
                        : Text(_hasMore ? '上拉加载更多' : '没有更多了'),
                  ),
                );
              }

              final t = _threads[index];
              final p = t.mainPost;
              final trimmedTitle = p.title.trim();
              final hasVisibleTitle =
                  trimmedTitle.isNotEmpty && trimmedTitle != '无标题';

              String? forumName;
              if (_selectedIsTimeline && _forumList != null) {
                final forum = _forumList!.forumList
                    .where((f) => f.id == p.forumId)
                    .firstOrNull;
                if (forum != null) {
                  forumName = normalizeForumLabel(forum.showName);
                }
              }

              return ThreadListItem(
                thumbUrl: p.thumbImageUrl,
                title: hasVisibleTitle ? trimmedTitle : null,
                content: p.content,
                cookie: p.userHash,
                time: p.postTime,
                isAdmin: p.isAdmin,
                isSage: p.isSage,
                replyCount: p.replyCount,
                forumName: forumName,
                onTap: () {
                  // Best-effort record visit at entry point.
                  // ignore: discarded_futures
                  _historyStore.recordVisit(
                    threadId: p.id,
                    title: hasVisibleTitle ? trimmedTitle : null,
                  );
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => ThreadPage(
                        mainPostId: p.id,
                        title: hasVisibleTitle ? trimmedTitle : null,
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
