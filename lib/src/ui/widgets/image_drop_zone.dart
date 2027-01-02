import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';

import '../../data/clipboard_image.dart';

/// Wraps [child] in a native desktop [DropTarget] that accepts supported image
/// files and renders a clear highlight overlay while dragging.
final class ImageDropZone extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final ValueChanged<String> onImageDropped;
  final VoidCallback? onUnsupportedDrop;

  const ImageDropZone({
    super.key,
    required this.child,
    required this.enabled,
    required this.onImageDropped,
    this.onUnsupportedDrop,
  });

  @override
  State<ImageDropZone> createState() => _ImageDropZoneState();
}

final class _ImageDropZoneState extends State<ImageDropZone> {
  bool _dragging = false;

  void _handleDragDone(DropDoneDetails details) {
    if (_dragging) {
      setState(() => _dragging = false);
    }
    if (!widget.enabled) return;

    for (final file in details.files) {
      final path = file.path;
      if (path.isNotEmpty &&
          isSupportedImagePath(path) &&
          File(path).existsSync()) {
        widget.onImageDropped(path);
        return;
      }
    }
    widget.onUnsupportedDrop?.call();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final showOverlay = _dragging && widget.enabled;

    return DropTarget(
      enable: widget.enabled,
      onDragEntered: (_) {
        if (!_dragging) setState(() => _dragging = true);
      },
      onDragExited: (_) {
        if (_dragging) setState(() => _dragging = false);
      },
      onDragDone: _handleDragDone,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (showOverlay)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.45),
                    border: Border.all(
                      color: cs.primary,
                      width: 2,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surface.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: cs.primary),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.image_outlined, color: cs.primary),
                          const SizedBox(width: 8),
                          Text(
                            '松开以添加图片',
                            style: TextStyle(
                              color: cs.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
