import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// Frame-rate independent smooth mouse-wheel scroll activity.
///
/// Accumulates consecutive wheel deltas onto a continuous target offset and
/// eases toward it via exponential decay (`1 - exp(-lambda * dt)`). Never
/// restarts or drops momentum on rapid wheel events, while snapping direction
/// cleanly when the user reverses scroll direction.
final class _SmoothWheelScrollActivity extends ScrollActivity {
  static const double _lambda = 16.0;
  static const double _minDt = 1.0 / 240.0;
  static const double _maxDt = 0.05;
  static const double _epsilon = 0.5;

  final SmoothScrollPosition _position;
  late final Ticker _ticker;

  double _targetPixels;
  double _velocity = 0.0;
  Duration _lastElapsed = Duration.zero;
  bool _disposed = false;

  _SmoothWheelScrollActivity(
    this._position, {
    required double initialTarget,
    required TickerProvider vsync,
  })  : _targetPixels = initialTarget,
        super(_position) {
    _ticker = vsync.createTicker(_tick);
    _ticker.start();
  }

  /// Adds a new mouse-wheel delta to the running target without resetting
  /// momentum. Reversing direction pivots cleanly from the current position.
  void addDelta(double delta) {
    if (_disposed || delta == 0.0) return;
    if (!_position.hasPixels || !_position.hasContentDimensions) return;

    final current = _position.pixels;
    final remaining = _targetPixels - current;
    final base = (remaining != 0.0 && remaining.sign != delta.sign)
        ? current
        : _targetPixels;

    _targetPixels = (base + delta).clamp(
      _position.minScrollExtent,
      _position.maxScrollExtent,
    );
  }

  void _tick(Duration elapsed) {
    if (_disposed) return;
    if (!_position.hasPixels || !_position.hasContentDimensions) {
      delegate.goIdle();
      return;
    }

    final rawDt = (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    final dt = rawDt <= 0.0 ? (1.0 / 60.0) : rawDt.clamp(_minDt, _maxDt);

    final current = _position.pixels;
    final remaining = _targetPixels - current;

    if (remaining.abs() <= _epsilon) {
      _velocity = 0.0;
      delegate.setPixels(_targetPixels);
      delegate.goIdle();
      return;
    }

    final factor = 1.0 - math.exp(-_lambda * dt);
    var next = current + remaining * factor;
    if ((_targetPixels - next).abs() <= _epsilon) {
      next = _targetPixels;
    }

    _velocity = (next - current) / dt;
    final overscroll = delegate.setPixels(next);

    if (_disposed) return;
    if (overscroll != 0.0 || (_targetPixels - _position.pixels).abs() <= _epsilon) {
      _velocity = 0.0;
      delegate.goIdle();
    }
  }

  @override
  void applyNewDimensions() {
    if (_position.hasContentDimensions) {
      _targetPixels = _targetPixels.clamp(
        _position.minScrollExtent,
        _position.maxScrollExtent,
      );
    }
  }

  @override
  bool get shouldIgnorePointer => false;

  @override
  bool get isScrolling => true;

  @override
  double get velocity => _velocity;

  @override
  void dispose() {
    _disposed = true;
    _ticker.dispose();
    super.dispose();
  }
}

/// A [ScrollPosition] that replaces instantaneous wheel snaps with a smooth,
/// continuous target-accumulating exponential decay animation.
class SmoothScrollPosition extends ScrollPositionWithSingleContext {
  bool _smoothEnabled = true;

  bool get smoothEnabled => _smoothEnabled;
  set smoothEnabled(bool value) {
    _smoothEnabled = value;
    if (!value && activity is _SmoothWheelScrollActivity) {
      goIdle();
    }
  }

  SmoothScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
    bool smoothEnabled = true,
  }) : _smoothEnabled = smoothEnabled;

  @override
  void pointerScroll(double delta) {
    if (!_smoothEnabled || !hasPixels || !hasContentDimensions) return;
    if (delta == 0.0) return;

    updateUserScrollDirection(
      -delta > 0.0 ? ScrollDirection.forward : ScrollDirection.reverse,
    );

    final currentActivity = activity;
    if (currentActivity is _SmoothWheelScrollActivity) {
      currentActivity.addDelta(delta);
      return;
    }

    final initialTarget =
        (pixels + delta).clamp(minScrollExtent, maxScrollExtent);
    if (initialTarget == pixels) return;

    beginActivity(
      _SmoothWheelScrollActivity(
        this,
        initialTarget: initialTarget,
        vsync: context.vsync,
      ),
    );
  }
}

/// A [ScrollController] that creates [SmoothScrollPosition] instead of the
/// default [ScrollPositionWithSingleContext].
class SmoothScrollController extends ScrollController {
  bool _smoothEnabled = true;

  SmoothScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
  });

  bool get smoothEnabled => _smoothEnabled;
  set smoothEnabled(bool value) {
    _smoothEnabled = value;
    for (final pos in positions) {
      if (pos is SmoothScrollPosition) {
        pos.smoothEnabled = value;
      }
    }
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return SmoothScrollPosition(
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
      smoothEnabled: _smoothEnabled,
    );
  }
}

enum _SmoothListMode { children, builder, separated }

/// Zero-rebuild drop-in replacement for `ListView` with smooth desktop
/// mouse-wheel scrolling powered by [SmoothScrollController].
class SmoothListView extends StatefulWidget {
  final _SmoothListMode _mode;
  final List<Widget>? children;
  final NullableIndexedWidgetBuilder? itemBuilder;
  final IndexedWidgetBuilder? separatorBuilder;
  final int? itemCount;

  final Axis scrollDirection;
  final bool reverse;
  final SmoothScrollController? controller;
  final bool? primary;
  final ScrollPhysics? physics;
  final bool shrinkWrap;
  final EdgeInsetsGeometry? padding;
  final double? itemExtent;
  final Widget? prototypeItem;
  final bool addAutomaticKeepAlives;
  final bool addRepaintBoundaries;
  final bool addSemanticIndexes;
  final double? cacheExtent;
  final int? semanticChildCount;
  final DragStartBehavior dragStartBehavior;
  final ScrollViewKeyboardDismissBehavior keyboardDismissBehavior;
  final String? restorationId;
  final Clip clipBehavior;

  const SmoothListView({
    super.key,
    required List<Widget> this.children,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.controller,
    this.primary,
    this.physics,
    this.shrinkWrap = false,
    this.padding,
    this.itemExtent,
    this.prototypeItem,
    this.addAutomaticKeepAlives = true,
    this.addRepaintBoundaries = true,
    this.addSemanticIndexes = true,
    this.cacheExtent,
    this.semanticChildCount,
    this.dragStartBehavior = DragStartBehavior.start,
    this.keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
    this.restorationId,
    this.clipBehavior = Clip.hardEdge,
  })  : _mode = _SmoothListMode.children,
        itemBuilder = null,
        separatorBuilder = null,
        itemCount = null;

  const SmoothListView.builder({
    super.key,
    required NullableIndexedWidgetBuilder this.itemBuilder,
    this.itemCount,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.controller,
    this.primary,
    this.physics,
    this.shrinkWrap = false,
    this.padding,
    this.itemExtent,
    this.prototypeItem,
    this.addAutomaticKeepAlives = true,
    this.addRepaintBoundaries = true,
    this.addSemanticIndexes = true,
    this.cacheExtent,
    this.semanticChildCount,
    this.dragStartBehavior = DragStartBehavior.start,
    this.keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
    this.restorationId,
    this.clipBehavior = Clip.hardEdge,
  })  : _mode = _SmoothListMode.builder,
        children = null,
        separatorBuilder = null;

  const SmoothListView.separated({
    super.key,
    required NullableIndexedWidgetBuilder this.itemBuilder,
    required IndexedWidgetBuilder this.separatorBuilder,
    required int this.itemCount,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.controller,
    this.primary,
    this.physics,
    this.shrinkWrap = false,
    this.padding,
    this.addAutomaticKeepAlives = true,
    this.addRepaintBoundaries = true,
    this.addSemanticIndexes = true,
    this.cacheExtent,
    this.dragStartBehavior = DragStartBehavior.start,
    this.keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
    this.restorationId,
    this.clipBehavior = Clip.hardEdge,
  })  : _mode = _SmoothListMode.separated,
        children = null,
        itemExtent = null,
        prototypeItem = null,
        semanticChildCount = null;

  @override
  State<SmoothListView> createState() => _SmoothListViewState();
}

class _SmoothListViewState extends State<SmoothListView> {
  SmoothScrollController? _ownedController;

  SmoothScrollController get _effectiveController {
    if (widget.controller != null) return widget.controller!;
    return _ownedController ??= SmoothScrollController();
  }

  @override
  void didUpdateWidget(covariant SmoothListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != null && _ownedController != null) {
      _ownedController!.dispose();
      _ownedController = null;
    }
  }

  @override
  void dispose() {
    _ownedController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _effectiveController;
    final primary = widget.primary ?? false;

    return switch (widget._mode) {
      _SmoothListMode.children => ListView(
          scrollDirection: widget.scrollDirection,
          reverse: widget.reverse,
          controller: controller,
          primary: primary,
          physics: widget.physics,
          shrinkWrap: widget.shrinkWrap,
          padding: widget.padding,
          itemExtent: widget.itemExtent,
          prototypeItem: widget.prototypeItem,
          addAutomaticKeepAlives: widget.addAutomaticKeepAlives,
          addRepaintBoundaries: widget.addRepaintBoundaries,
          addSemanticIndexes: widget.addSemanticIndexes,
          cacheExtent: widget.cacheExtent,
          semanticChildCount: widget.semanticChildCount,
          dragStartBehavior: widget.dragStartBehavior,
          keyboardDismissBehavior: widget.keyboardDismissBehavior,
          restorationId: widget.restorationId,
          clipBehavior: widget.clipBehavior,
          children: widget.children!,
        ),
      _SmoothListMode.builder => ListView.builder(
          scrollDirection: widget.scrollDirection,
          reverse: widget.reverse,
          controller: controller,
          primary: primary,
          physics: widget.physics,
          shrinkWrap: widget.shrinkWrap,
          padding: widget.padding,
          itemExtent: widget.itemExtent,
          prototypeItem: widget.prototypeItem,
          itemBuilder: widget.itemBuilder!,
          itemCount: widget.itemCount,
          addAutomaticKeepAlives: widget.addAutomaticKeepAlives,
          addRepaintBoundaries: widget.addRepaintBoundaries,
          addSemanticIndexes: widget.addSemanticIndexes,
          cacheExtent: widget.cacheExtent,
          semanticChildCount: widget.semanticChildCount,
          dragStartBehavior: widget.dragStartBehavior,
          keyboardDismissBehavior: widget.keyboardDismissBehavior,
          restorationId: widget.restorationId,
          clipBehavior: widget.clipBehavior,
        ),
      _SmoothListMode.separated => ListView.separated(
          scrollDirection: widget.scrollDirection,
          reverse: widget.reverse,
          controller: controller,
          primary: primary,
          physics: widget.physics,
          shrinkWrap: widget.shrinkWrap,
          padding: widget.padding,
          itemBuilder: widget.itemBuilder!,
          separatorBuilder: widget.separatorBuilder!,
          itemCount: widget.itemCount!,
          addAutomaticKeepAlives: widget.addAutomaticKeepAlives,
          addRepaintBoundaries: widget.addRepaintBoundaries,
          addSemanticIndexes: widget.addSemanticIndexes,
          cacheExtent: widget.cacheExtent,
          dragStartBehavior: widget.dragStartBehavior,
          keyboardDismissBehavior: widget.keyboardDismissBehavior,
          restorationId: widget.restorationId,
          clipBehavior: widget.clipBehavior,
        ),
    };
  }
}

/// A drop-in replacement for [SingleChildScrollView] that uses
/// [SmoothScrollController] for smooth wheel scrolling on desktop.
class SmoothSingleChildScrollView extends StatefulWidget {
  final Axis scrollDirection;
  final bool reverse;
  final EdgeInsetsGeometry? padding;
  final Widget child;
  final Clip clipBehavior;

  const SmoothSingleChildScrollView({
    super.key,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.padding,
    required this.child,
    this.clipBehavior = Clip.hardEdge,
  });

  @override
  State<SmoothSingleChildScrollView> createState() =>
      _SmoothSingleChildScrollViewState();
}

class _SmoothSingleChildScrollViewState
    extends State<SmoothSingleChildScrollView> {
  late final SmoothScrollController _controller;

  @override
  void initState() {
    super.initState();
    _controller = SmoothScrollController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _controller,
      scrollDirection: widget.scrollDirection,
      reverse: widget.reverse,
      padding: widget.padding,
      clipBehavior: widget.clipBehavior,
      child: widget.child,
    );
  }
}
