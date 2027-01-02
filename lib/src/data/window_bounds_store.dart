import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Persisted main window size, position, and maximized state.
final class WindowBounds {
  static const double minWidth = 640.0;
  static const double minHeight = 480.0;
  static const double maxDimension = 10000.0;
  static const double minCoord = -10000.0;
  static const double maxCoord = 20000.0;

  final double width;
  final double height;
  final double? x;
  final double? y;
  final bool maximized;

  const WindowBounds({
    required this.width,
    required this.height,
    this.x,
    this.y,
    this.maximized = false,
  });

  /// Returns true iff size and optional coordinates are finite and sane.
  /// Allows negative `x`/`y` to support multi-monitor layouts.
  bool get isValid {
    if (!width.isFinite || !height.isFinite) return false;
    if (width < minWidth || width > maxDimension) return false;
    if (height < minHeight || height > maxDimension) return false;
    if (x != null) {
      if (!x!.isFinite || x! < minCoord || x! > maxCoord) return false;
    }
    if (y != null) {
      if (!y!.isFinite || y! < minCoord || y! > maxCoord) return false;
    }
    return true;
  }

  Map<String, Object?> toJson() => {
        'width': width,
        'height': height,
        'x': x,
        'y': y,
        'maximized': maximized,
      };

  static WindowBounds? fromJson(Map<String, dynamic> json) {
    final width = (json['width'] as num?)?.toDouble();
    final height = (json['height'] as num?)?.toDouble();
    if (width == null || height == null) return null;
    final x = (json['x'] as num?)?.toDouble();
    final y = (json['y'] as num?)?.toDouble();
    final maximized = json['maximized'] as bool? ?? false;
    final bounds = WindowBounds(
      width: width,
      height: height,
      x: x,
      y: y,
      maximized: maximized,
    );
    return bounds.isValid ? bounds : null;
  }
}

/// Persists [WindowBounds] via [SharedPreferences].
final class WindowBoundsStore {
  static const String _kBounds = 'xdnmb.windowBounds.v1';

  const WindowBoundsStore();

  Future<WindowBounds?> read() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_kBounds);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return WindowBounds.fromJson(
        decoded.map((k, v) => MapEntry(k.toString(), v)),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> write(WindowBounds bounds) async {
    if (!bounds.isValid) return;
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kBounds, jsonEncode(bounds.toJson()));
  }

  Future<void> clear() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kBounds);
  }
}
