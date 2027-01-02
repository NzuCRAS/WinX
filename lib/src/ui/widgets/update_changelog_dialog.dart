import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Formats an update changelog string with a consistent empty fallback.
String formatUpdateChangelogText(String? changelog) {
  final trimmed = changelog?.trim() ?? '';
  return trimmed.isEmpty ? '（无更新说明）' : trimmed;
}

final _inlineTokenRe = RegExp(
  r'\*\*([^*]+)\*\*|`([^`]+)`|(https?://[^\s"<>(){}\[\]]+)',
);
final _headingRe = RegExp(r'^(#{1,3})\s+(.*)$');
final _bulletRe = RegExp(r'^[-*]\s+(.*)$');
final _trailingUrlPunctRe =
    RegExp(r'''[.,;:!?)\]}'"\s。，、；：！？）】》」』]+$''');

/// Lightweight zero-dependency Markdown-to-InlineSpan converter for release
/// changelogs. Supports headings (`#`/`##`/`###`), bullet lists (`- `/`* `),
/// `**bold**`, `` `code` ``, and clickable `https://...` URLs.
List<InlineSpan> buildChangelogSpans(
  String text, {
  required TextStyle baseStyle,
  required ColorScheme colorScheme,
  List<GestureRecognizer>? recognizers,
  VoidCallback Function(Uri uri)? onLinkTapBuilder,
}) {
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = normalized.split('\n');
  final spans = <InlineSpan>[];

  void addInline(String line, TextStyle lineStyle) {
    var cursor = 0;
    for (final m in _inlineTokenRe.allMatches(line)) {
      if (m.start > cursor) {
        spans.add(TextSpan(
          text: line.substring(cursor, m.start),
          style: lineStyle,
        ));
      }

      final boldText = m.group(1);
      final codeText = m.group(2);
      final urlRaw = m.group(3);

      if (boldText != null) {
        spans.add(TextSpan(
          text: boldText,
          style: lineStyle.copyWith(fontWeight: FontWeight.w700),
        ));
      } else if (codeText != null) {
        spans.add(TextSpan(
          text: ' $codeText ',
          style: lineStyle.copyWith(
            fontFamily: 'monospace',
            backgroundColor: colorScheme.surfaceContainerHighest,
            fontSize: ((lineStyle.fontSize ?? 14) * 0.92).clamp(10, 999),
          ),
        ));
      } else if (urlRaw != null) {
        final cleanUrl = urlRaw.replaceAll(_trailingUrlPunctRe, '');
        final trailing = urlRaw.substring(cleanUrl.length);
        final uri = Uri.tryParse(cleanUrl);
        TapGestureRecognizer? recognizer;
        if (uri != null && recognizers != null) {
          recognizer = TapGestureRecognizer()
            ..onTap = onLinkTapBuilder != null
                ? onLinkTapBuilder(uri)
                : () {
                    launchUrl(uri, mode: LaunchMode.externalApplication);
                  };
          recognizers.add(recognizer);
        }
        spans.add(TextSpan(
          text: cleanUrl,
          style: lineStyle.copyWith(
            color: colorScheme.primary,
            decoration: TextDecoration.underline,
          ),
          recognizer: recognizer,
        ));
        if (trailing.isNotEmpty) {
          spans.add(TextSpan(text: trailing, style: lineStyle));
        }
      }

      cursor = m.end;
    }

    if (cursor < line.length) {
      spans.add(TextSpan(text: line.substring(cursor), style: lineStyle));
    }
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final headingMatch = _headingRe.firstMatch(line);
    if (headingMatch != null) {
      final level = headingMatch.group(1)!.length;
      final content = headingMatch.group(2)!;
      final baseSize = baseStyle.fontSize ?? 14;
      final scale = level == 1
          ? 1.25
          : level == 2
              ? 1.12
              : 1.04;
      addInline(
        content,
        baseStyle.copyWith(
          fontWeight: FontWeight.w700,
          fontSize: baseSize * scale,
        ),
      );
    } else {
      final bulletMatch = _bulletRe.firstMatch(line);
      if (bulletMatch != null) {
        spans.add(TextSpan(text: '• ', style: baseStyle));
        addInline(bulletMatch.group(1)!, baseStyle);
      } else {
        addInline(line, baseStyle);
      }
    }

    if (i < lines.length - 1) {
      spans.add(TextSpan(text: '\n', style: baseStyle));
    }
  }

  return spans;
}

/// Renders a changelog string using lightweight Markdown formatting with
/// selectable text and properly disposed link gesture recognizers.
final class ChangelogMarkdownText extends StatefulWidget {
  final String? changelog;
  final TextStyle? style;

  const ChangelogMarkdownText({
    super.key,
    required this.changelog,
    this.style,
  });

  @override
  State<ChangelogMarkdownText> createState() => _ChangelogMarkdownTextState();
}

final class _ChangelogMarkdownTextState extends State<ChangelogMarkdownText> {
  final List<GestureRecognizer> _recognizers = [];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final theme = Theme.of(context);
    final baseStyle = (widget.style ??
            theme.textTheme.bodyMedium?.copyWith(height: 1.5) ??
            const TextStyle(height: 1.5))
        .copyWith(color: widget.style?.color ?? theme.colorScheme.onSurface);
    final formatted = formatUpdateChangelogText(widget.changelog);
    final spans = buildChangelogSpans(
      formatted,
      baseStyle: baseStyle,
      colorScheme: theme.colorScheme,
      recognizers: _recognizers,
    );
    return SelectableText.rich(
      TextSpan(style: baseStyle, children: spans),
    );
  }
}

/// Shows the post-update changelog dialog on startup.
///
/// Returns `true` iff the user checked "此后不再显示" and confirmed.
/// Dismissing without checking (or pressing Escape / tapping outside) returns
/// `false` so the dialog will appear again on the next launch.
Future<bool> showUpdateChangelogDialog(
  BuildContext context, {
  required String version,
  required String? changelog,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      var dontShowAgain = false;
      return StatefulBuilder(
        builder: (dialogContext, setState) => AlertDialog(
          title: Text('已更新至 $version'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '本次更新内容：',
                  style: Theme.of(dialogContext)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: ChangelogMarkdownText(changelog: changelog),
                  ),
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  value: dontShowAgain,
                  onChanged: (v) => setState(() => dontShowAgain = v ?? false),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('此后不再显示'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(dontShowAgain),
              child: const Text('确定'),
            ),
          ],
        ),
      );
    },
  );

  return result == true;
}

/// Card displayed in "设置 → 关于" showing the same update changelog content.
final class UpdateChangelogCard extends StatelessWidget {
  final String version;
  final String? changelog;

  const UpdateChangelogCard({
    super.key,
    required this.version,
    required this.changelog,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Card(
      margin: const EdgeInsets.only(top: 12),
      elevation: 0,
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.new_releases_outlined, size: 18, color: cs.primary),
                const SizedBox(width: 8),
                Text(
                  '本次更新内容（$version）',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ChangelogMarkdownText(changelog: changelog),
          ],
        ),
      ),
    );
  }
}
