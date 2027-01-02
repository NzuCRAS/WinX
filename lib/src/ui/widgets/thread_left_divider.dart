import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Draggable divider used inside [ThreadPage] to adjust the reading pane's
/// left margin.
final class ThreadLeftDivider extends StatefulWidget {
  final double margin;
  final double maxMargin;
  final ValueChanged<double> onMarginChanged;
  final ValueChanged<double>? onMarginChangeEnd;

  const ThreadLeftDivider({
    super.key,
    required this.margin,
    required this.maxMargin,
    required this.onMarginChanged,
    this.onMarginChangeEnd,
  });

  @override
  State<ThreadLeftDivider> createState() => _ThreadLeftDividerState();
}

final class _ThreadLeftDividerState extends State<ThreadLeftDivider> {
  bool _hovering = false;
  bool _dragging = false;
  double _currentMargin = 0;

  @override
  void initState() {
    super.initState();
    _currentMargin = widget.margin;
  }

  @override
  void didUpdateWidget(covariant ThreadLeftDivider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.margin != oldWidget.margin) {
      _currentMargin = widget.margin;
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
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (_) {
          setState(() {
            _dragging = true;
            _currentMargin = widget.margin;
          });
        },
        onHorizontalDragEnd: (_) {
          setState(() => _dragging = false);
          widget.onMarginChangeEnd?.call(_currentMargin);
        },
        onHorizontalDragCancel: () {
          setState(() => _dragging = false);
          widget.onMarginChangeEnd?.call(_currentMargin);
        },
        onHorizontalDragUpdate: (details) {
          _currentMargin =
              (_currentMargin + details.delta.dx).clamp(0.0, widget.maxMargin);
          widget.onMarginChanged(_currentMargin);
        },
        child: Tooltip(
          message: '拖动调整左侧留白',
          child: Container(
            width: 10,
            color: active
                ? cs.primary.withValues(alpha: 0.08)
                : Colors.transparent,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: active ? 3 : 1,
                color: active
                    ? cs.primary.withValues(alpha: 0.6)
                    : cs.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
