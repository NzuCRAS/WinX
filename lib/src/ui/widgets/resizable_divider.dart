import 'package:flutter/material.dart';

/// A vertical divider that can be dragged horizontally to resize an adjacent
/// panel. Shows a resize cursor on hover.
final class ResizableDivider extends StatefulWidget {
  final double width;
  final double minWidth;
  final double maxWidth;
  final ValueChanged<double> onWidthChanged;
  final ValueChanged<double>? onWidthChangeEnd;

  /// When true, inverts the drag direction so that dragging right
  /// increases width (useful when the divider sits on the right side
  /// of the panel being resized, e.g. the left sidebar).
  final bool inverted;

  const ResizableDivider({
    super.key,
    required this.width,
    required this.minWidth,
    required this.maxWidth,
    required this.onWidthChanged,
    this.onWidthChangeEnd,
    this.inverted = false,
  });

  @override
  State<ResizableDivider> createState() => _ResizableDividerState();
}

final class _ResizableDividerState extends State<ResizableDivider> {
  bool _hovering = false;
  bool _dragging = false;
  double _currentWidth = 0;

  @override
  void initState() {
    super.initState();
    _currentWidth = widget.width;
  }

  @override
  void didUpdateWidget(covariant ResizableDivider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.width != oldWidget.width) {
      _currentWidth = widget.width;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final active = _hovering || _dragging;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) {
          setState(() {
            _dragging = true;
            _currentWidth = widget.width;
          });
        },
        onHorizontalDragEnd: (_) {
          setState(() => _dragging = false);
          widget.onWidthChangeEnd?.call(_currentWidth);
        },
        onHorizontalDragCancel: () {
          setState(() => _dragging = false);
          widget.onWidthChangeEnd?.call(_currentWidth);
        },
        onHorizontalDragUpdate: (details) {
          final delta = widget.inverted ? details.delta.dx : -details.delta.dx;
          _currentWidth = (_currentWidth + delta).clamp(
            widget.minWidth,
            widget.maxWidth,
          );
          widget.onWidthChanged(_currentWidth);
        },
        child: SizedBox(
          width: 8,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: active ? 3 : 1,
              color: active
                  ? cs.primary.withValues(alpha: 0.6)
                  : cs.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
        ),
      ),
    );
  }
}
