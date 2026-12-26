import 'package:flutter/material.dart';

/// Formats an update changelog string with a consistent empty fallback.
String formatUpdateChangelogText(String? changelog) {
  final trimmed = changelog?.trim() ?? '';
  return trimmed.isEmpty ? '（无更新说明）' : trimmed;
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
  final formatted = formatUpdateChangelogText(changelog);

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
                    child: SelectableText(
                      formatted,
                      style: Theme.of(dialogContext)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(height: 1.5),
                    ),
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
    final formatted = formatUpdateChangelogText(changelog);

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
            SelectableText(
              formatted,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}
