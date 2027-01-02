import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:xdnmb_api/xdnmb_api.dart' as api;

import '../../app/app_state.dart';
import '../../app/composer_controller.dart';
import '../../app/composer_submit_service.dart';
import '../../app/cookie_controller.dart';
import '../../app/settings_controller.dart';
import '../../data/cookie_store.dart';
import '../pages/settings/shortcut_settings_page.dart';
import 'composer_editor.dart';
import 'image_drop_zone.dart';
import '../windows/image_viewer_window_helper.dart';

export '../../app/composer_submit_service.dart' show computeReplyPageFromCount;

final class _SendPostIntent extends Intent {
  const _SendPostIntent();
}

/// The composer shown as an embedded panel (docked to the right side).
/// Contains a header toolbar, the editor form, optional image preview,
/// and bottom action buttons.
final class ComposerPanel extends StatelessWidget {
  final VoidCallback? onSubmitSuccess;

  const ComposerPanel({super.key, this.onSubmitSuccess});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ComposerController>();
    final cs = Theme.of(context).colorScheme;

    final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
    final settings = context.watch<SettingsController>();
    final sendShortcut = parseShortcutActivator(
      settings.shortcuts['send'] ?? 'Control+Enter',
    );
    final shortcuts = <ShortcutActivator, Intent>{};
    if (sendShortcut != null) {
      shortcuts[sendShortcut] = const _SendPostIntent();
    }

    return Shortcuts(
      shortcuts: shortcuts,
      child: Actions(
        actions: {
          _SendPostIntent: CallbackAction<_SendPostIntent>(
            onInvoke: (_) {
              if (!controller.posting) {
                _submit(context);
              }
              return null;
            },
          ),
        },
        child: ImageDropZone(
      enabled: !controller.posting && isCurrentRoute,
      onImageDropped: (path) {
        controller.setImagePath(path);
        controller.onImageChanged();
      },
      onUnsupportedDrop: () {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('仅支持 png/jpg/jpeg/webp/bmp/gif 图片文件'),
          ),
        );
      },
      child: Material(
        color: cs.surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Header ──
            Container(
              color: cs.surfaceContainerHighest,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      controller.windowTitle,
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // Pop out to independent window
                  IconButton(
                    tooltip: '摘出为独立窗口',
                    onPressed: controller.posting
                        ? null
                        : () => controller.popOutToWindow(),
                    icon: const Icon(Icons.open_in_new_outlined),
                    iconSize: 20,
                  ),
                  // Close
                  IconButton(
                    tooltip: '关闭',
                    onPressed:
                        controller.posting ? null : () => controller.close(),
                    icon: const Icon(Icons.close),
                    iconSize: 20,
                  ),
                ],
              ),
            ),

            const Divider(height: 1),

            // ── Image preview (if any) ──
            if (controller.imagePath != null)
              _ImagePreview(
                path: controller.imagePath!,
                onClear: controller.posting
                    ? null
                    : () {
                        controller.setImagePath(null);
                        controller.onImageChanged();
                      },
              ),

            // ── Editor form ──
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: ComposerEditor(
                  controller: controller,
                  onSubmit: () => _submit(context),
                ),
              ),
            ),

            // ── Bottom actions ──
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed:
                        controller.posting ? null : () => controller.close(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed:
                        controller.posting ? null : () => _submit(context),
                    child: controller.posting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('发送'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
        ),
      ),
    );
  }

  Future<void> _submit(BuildContext context) async {
    final result = await _doSubmit(context);
    if (result == true) {
      onSubmitSuccess?.call();
    }
  }

  Future<bool?> _doSubmit(BuildContext context) async {
    final controller = context.read<ComposerController>();
    final app = context.read<AppState>();
    final cookieCtrl = context.read<CookieController>();

    final selectedSlot = cookieCtrl.slots.cast<CookieSlot?>().firstWhere(
          (s) => s?.id == controller.selectedCookieSlotId,
          orElse: () => null,
        );
    final cookie = selectedSlot == null
        ? null
        : api.XdnmbCookie(selectedSlot.userHash, name: selectedSlot.name).cookie;

    if (cookie == null || cookie.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('发言需要设置"默认发言饼干"')),
      );
      return false;
    }

    final content = controller.contentCtrl.text;
    final title = controller.titleCtrl.text.trim().isEmpty
        ? null
        : controller.titleCtrl.text.trim();
    final isReply = controller.isReply;
    final forumId = controller.args?.forumId;
    var mainPostId = controller.args?.mainPostId;

    if (content.trim().isEmpty && controller.imagePath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('内容不能为空（除非选择了一张图片）')),
      );
      return false;
    }

    controller.setPosting(true);

    try {
      await submitComposerPost(
        app: app,
        cookie: cookie,
        isReply: isReply,
        forumId: forumId,
        mainPostId: mainPostId,
        content: content,
        title: title,
        imagePath: controller.imagePath,
        watermark: controller.watermark,
        awaitHistory: false,
      );

      if (!context.mounted) return null;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('发送成功')));

      // Give user time to read the toast before closing.
      await Future.delayed(const Duration(milliseconds: 600));
      if (!context.mounted) return null;

      await controller.clearDraft();
      controller.resetState();
      controller.close();
      return true;
    } catch (e) {
      if (!context.mounted) return null;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('发送失败：$e')));
      return false;
    } finally {
      controller.setPosting(false);
    }
  }

}

/// Compact image preview shown inside the panel.
/// Tapping the thumbnail opens the image in a standalone editor window.
final class _ImagePreview extends StatelessWidget {
  final String path;
  final VoidCallback? onClear;

  const _ImagePreview({required this.path, this.onClear});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final file = File(path);
    final name = file.uri.pathSegments.isEmpty
        ? path
        : file.uri.pathSegments.last;

    return Container(
      color: cs.surfaceContainerLowest,
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      child: Row(
        children: [
          InkWell(
            onTap: () => openImageEditorWindow(path),
            borderRadius: BorderRadius.circular(6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.file(
                file,
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (onClear != null)
            IconButton(
              tooltip: '移除图片',
              onPressed: onClear,
              icon: const Icon(Icons.delete_outline, size: 20),
            ),
        ],
      ),
    );
  }
}
