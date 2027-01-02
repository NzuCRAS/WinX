import 'package:flutter/material.dart';
import 'package:xdnmb_api/xdnmb_api.dart' as api;

import '../../app/settings_controller.dart';
import '../../data/forum_groups.dart';
import 'smooth_scroll.dart';

final _fontTagRe = RegExp(
  r'<font\s+color="([^"]+)">([\s\S]*?)<\/font>',
  caseSensitive: false,
);

/// Normalizes forum label HTML fragments into plain text for list previews,
/// tooltips, and headers.
String normalizeForumLabel(String input) {
  var s = input;
  s = s.replaceAll(RegExp(r'<\s*br\s*\/?>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'<\s*\/p\s*>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'<\s*p\s*>', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'<\s*\/\s*font\s*>', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'<\s*font\b[^>]*>', caseSensitive: false), '');
  s = s.replaceAll(RegExp(r'<[^>]+>'), '');
  s = s
      .replaceAll('&gt;', '>')
      .replaceAll('&lt;', '<')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  s = s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  s = s.replaceAll(RegExp(r'\n{2,}'), '\n');
  return s;
}

/// Parses forum names that contain simple `<font color="...">text</font>` tags
/// into a styled [TextSpan].
TextSpan parseForumNameToSpan(
  String raw,
  TextStyle? baseStyle,
) {
  var normalizedRaw = normalizeForumLabel(raw);
  normalizedRaw = normalizedRaw.replaceAll(RegExp(r'\n\s*'), '');
  final matches = _fontTagRe.allMatches(normalizedRaw).toList(growable: false);
  if (matches.isEmpty) {
    return TextSpan(text: normalizedRaw, style: baseStyle);
  }

  Color? colorFromSpec(String spec) {
    final s = spec.trim();
    if (s.isEmpty) return null;

    if (s.startsWith('#')) {
      final hex = s.substring(1);
      if (hex.length == 6) {
        final v = int.tryParse(hex, radix: 16);
        return v == null ? null : Color(0xFF000000 | v);
      }
      if (hex.length == 8) {
        final v = int.tryParse(hex, radix: 16);
        return v == null ? null : Color(v);
      }
    }

    switch (s.toLowerCase()) {
      case 'deepskyblue':
        return const Color(0xFF00BFFF);
      case 'red':
        return Colors.red;
      case 'blue':
        return Colors.blue;
      case 'skyblue':
        return const Color(0xFF87CEEB);
      case 'dodgerblue':
        return const Color(0xFF1E90FF);
      default:
        return null;
    }
  }

  final spans = <InlineSpan>[];
  var cursor = 0;

  for (final m in matches) {
    if (m.start > cursor) {
      spans.add(TextSpan(
        text: normalizedRaw.substring(cursor, m.start),
        style: baseStyle,
      ));
    }

    final colorSpec = m.group(1) ?? '';
    final innerText = m.group(2) ?? '';
    final c = colorFromSpec(colorSpec);
    spans.add(TextSpan(
      text: innerText,
      style: c == null ? baseStyle : baseStyle?.copyWith(color: c),
    ));

    cursor = m.end;
  }

  if (cursor < normalizedRaw.length) {
    spans.add(TextSpan(
      text: normalizedRaw.substring(cursor),
      style: baseStyle,
    ));
  }

  return TextSpan(style: baseStyle, children: spans);
}

/// Left navigation sidebar displaying app header, quick section buttons,
/// pinned common forums, timelines, and forum groups.
final class HomeSidebar extends StatelessWidget {
  final api.ForumList forumList;
  final SettingsController settings;
  final SmoothScrollController scrollController;
  final bool expanded;
  final int sectionIndex;
  final int? selectedForumId;
  final Set<int> commonForumIds;
  final VoidCallback onToggleExpanded;
  final ValueChanged<int> onSelectSection;
  final Future<void> Function(api.Forum forum) onSelectForum;
  final Future<void> Function(api.Forum forum) onToggleCommonForum;

  const HomeSidebar({
    super.key,
    required this.forumList,
    required this.settings,
    required this.scrollController,
    required this.expanded,
    required this.sectionIndex,
    required this.selectedForumId,
    required this.commonForumIds,
    required this.onToggleExpanded,
    required this.onSelectSection,
    required this.onSelectForum,
    required this.onToggleCommonForum,
  });

  @override
  Widget build(BuildContext context) {
    final groups = buildSidebarGroups(forumList);
    final commonForums = forumList.forumList
        .where((f) => commonForumIds.contains(f.id))
        .toList(growable: false);

    final theme = Theme.of(context);
    final baseTextStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: settings.contentFontSize,
      height: settings.contentLineHeight,
      fontWeight: settings.contentFontWeight,
      fontFamily: settings.contentFontFamily,
      fontFamilyFallback: settings.contentFontFallback,
    );
    final uiTextStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: settings.contentFontSize,
      height: settings.contentLineHeight,
      fontWeight: settings.uiFontWeight,
      fontFamily: settings.uiFontFamily,
      fontFamilyFallback: settings.uiFontFallback,
    );

    return Material(
      color: theme.colorScheme.surface,
      child: DefaultTextStyle(
        style: baseTextStyle ?? const TextStyle(),
        child: SmoothListView(
          controller: scrollController,
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (expanded)
                        InkWell(
                          onTap: () => onSelectSection(0),
                          borderRadius: BorderRadius.circular(8),
                          child: Image.asset(
                            'assets/岛娘.png',
                            width: 34,
                            height: 34,
                          ),
                        )
                      else
                        Expanded(
                          child: Center(
                            child: InkWell(
                              onTap: () => onSelectSection(0),
                              borderRadius: BorderRadius.circular(8),
                              child: Image.asset(
                                'assets/岛娘.png',
                                width: 34,
                                height: 34,
                              ),
                            ),
                          ),
                        ),
                      if (expanded) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            onTap: () => onSelectSection(0),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Text(
                                'xdnmb',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontFamilyFallback: settings.uiFontFallback,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment:
                        expanded ? Alignment.centerRight : Alignment.center,
                    child: IconButton(
                      tooltip: expanded ? '收起侧栏' : '展开侧栏',
                      onPressed: onToggleExpanded,
                      icon: Icon(
                        expanded ? Icons.chevron_left : Icons.chevron_right,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!expanded)
              const SizedBox(height: 8)
            else ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Wrap(
                  alignment: WrapAlignment.start,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _SidebarAction(
                      icon: Icons.rss_feed_outlined,
                      label: '订阅',
                      expanded: expanded,
                      selected: sectionIndex == 2,
                      onTap: () => onSelectSection(2),
                    ),
                    _SidebarAction(
                      icon: Icons.history,
                      label: '历史',
                      expanded: expanded,
                      selected: sectionIndex == 3,
                      onTap: () => onSelectSection(3),
                    ),
                    _SidebarAction(
                      icon: Icons.edit_note_outlined,
                      label: '发言',
                      expanded: expanded,
                      selected: sectionIndex == 4,
                      onTap: () => onSelectSection(4),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              if (commonForums.isNotEmpty)
                ExpansionTile(
                  title: Text('常用', style: uiTextStyle),
                  initiallyExpanded: true,
                  children: [
                    for (final forum in commonForums)
                      InkWell(
                        onSecondaryTap: () => onToggleCommonForum(forum),
                        child: ListTile(
                          dense: true,
                          selected:
                              forum.id == selectedForumId && sectionIndex == 1,
                          trailing: const Icon(Icons.push_pin, size: 16),
                          title: Text.rich(
                            parseForumNameToSpan(
                              forum.showName,
                              baseTextStyle,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => onSelectForum(forum),
                        ),
                      ),
                  ],
                ),
              ...groups.map((g) {
                if (g.title == '时间线') {
                  final timelines = g.timelines ?? const <api.Timeline>[];
                  String displayNameOf(api.Timeline t) {
                    final dn = t.displayName.trim();
                    return dn.isNotEmpty ? dn : t.name.trim();
                  }

                  final sortedTimelines = timelines.toList()
                    ..sort((a, b) => a.id.compareTo(b.id));

                  return ExpansionTile(
                    title: Text('时间线', style: uiTextStyle),
                    initiallyExpanded: false,
                    children: [
                      if (timelines.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                          child: Text(
                            '（暂未获取到子时间线）',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: (settings.contentFontSize - 2)
                                  .clamp(10, 999),
                              height: settings.contentLineHeight,
                              fontFamilyFallback: settings.uiFontFallback,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      for (final t in sortedTimelines)
                        ListTile(
                          dense: true,
                          selected:
                              t.id == selectedForumId && sectionIndex == 1,
                          title: Text(
                            displayNameOf(t),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => onSelectForum(
                            api.Forum(
                              id: t.id,
                              name: t.name,
                              displayName: t.displayName,
                              message: t.message,
                              forumGroupId: -1,
                              sort: t.id,
                              threadCount: 0,
                            ),
                          ),
                        ),
                    ],
                  );
                }

                return ExpansionTile(
                  title: Text(g.title, style: uiTextStyle),
                  initiallyExpanded: false,
                  children: [
                    for (final forum in g.forums)
                      InkWell(
                        onSecondaryTap: () => onToggleCommonForum(forum),
                        child: ListTile(
                          dense: true,
                          selected:
                              forum.id == selectedForumId && sectionIndex == 1,
                          trailing: commonForumIds.contains(forum.id)
                              ? const Icon(Icons.push_pin, size: 16)
                              : null,
                          title: Text.rich(
                            parseForumNameToSpan(
                              forum.showName,
                              baseTextStyle,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => onSelectForum(forum),
                        ),
                      ),
                  ],
                );
              }),
            ],
            if (!expanded)
              ...groups
                  .where((g) => g.title != '时间线')
                  .expand((g) => g.forums)
                  .map((forum) {
                return IconButton(
                  tooltip: normalizeForumLabel(forum.showName),
                  onPressed: () => onSelectForum(forum),
                  icon: const Icon(Icons.forum_outlined),
                );
              }),
          ],
        ),
      ),
    );
  }
}

final class _SidebarAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool expanded;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarAction({
    required this.icon,
    required this.label,
    required this.expanded,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = selected ? cs.primaryContainer : cs.surfaceContainerHighest;
    final fg = selected ? cs.onPrimaryContainer : cs.onSurfaceVariant;

    if (!expanded) {
      return Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(icon, color: fg),
          ),
        ),
      );
    }

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: fg, size: 18),
              const SizedBox(width: 8),
              Text(
                label,
                style:
                    Theme.of(context).textTheme.labelLarge?.copyWith(color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
