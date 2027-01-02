import 'package:flutter/material.dart';

/// Shows the thread page-jump dialog.
///
/// Returns:
/// - `1` when the user taps "跳转到串首"
/// - `-1` when the user taps "跳转到串尾"
/// - a positive 1-based page number when confirmed
/// - `null` when cancelled
Future<int?> showThreadJumpPageDialog(
  BuildContext context, {
  required int currentPage,
  int? maxPageHint,
}) async {
  final controller = TextEditingController(text: '$currentPage');
  try {
    return await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('跳转到页'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Tooltip(
                  message: '跳转到串首',
                  child: IconButton(
                    onPressed: () => Navigator.pop(dialogContext, 1),
                    icon: const Icon(Icons.first_page),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: controller,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    decoration: InputDecoration(
                      hintText: '页码',
                      helperText: maxPageHint != null
                          ? '第 $currentPage 页 / 共 $maxPageHint 页'
                          : '第 $currentPage 页',
                    ),
                  ),
                ),
                Tooltip(
                  message: '跳转到串尾',
                  child: IconButton(
                    onPressed: () => Navigator.pop(dialogContext, -1),
                    icon: const Icon(Icons.last_page),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final v = int.tryParse(controller.text.trim());
              if (v == null || v <= 0) return;
              Navigator.pop(dialogContext, v);
            },
            child: const Text('跳转'),
          ),
        ],
      ),
    );
  } finally {
    controller.dispose();
  }
}
