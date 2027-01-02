import 'dart:convert';

import 'package:flutter/material.dart';

import 'font_config.dart';

/// Immutable aggregate of all user settings.
///
/// Stored as JSON on disk and loaded on startup. Version field allows
/// forward-compatible migrations.
final class AppSettings {
  static const int currentVersion = 2;
  static const Object _unset = Object();

  final int version;

  // ── Appearance ──
  final ThemeMode themeMode;

  // ── Content text (API data) ──
  final FontConfig contentFont;

  // ── UI text (labels, buttons, meta rows) ──
  final FontConfig uiFont;

  // ── Browse behaviour ──
  final bool autoLoadOnScroll;
  final bool showImageInThread;
  final bool showLineBreakIndicator;
  final double threadPreloadDistance;
  final int previewMaxLines;

  // ── Cache / debug ──
  final bool enableDebugLog;
  final int threadCacheTtlMinutes;

  // ── Storage paths ──
  final String? databaseDirectory;
  final String? downloadDirectory;

  // ── Shortcuts ──
  static const Map<String, String> defaultShortcuts = {
    'back': 'Escape',
    'search': 'Control+F',
    'refresh': 'Control+R',
    'send': 'Control+Enter',
    'jumpPage': 'Control+G',
  };

  /// Map of shortcut action id → key combination label.
  /// e.g. {"back": "Escape", "send": "Control+Enter"}
  final Map<String, String> shortcuts;

  // ── Sidebar ──
  final double? sidebarWidth;

  // ── Thread view ──
  final double? threadLeftMargin;

  // ── Update ──
  final bool autoCheckUpdate;
  final DateTime? lastUpdateCheckAt;
  final String? lastUpdatedVersion;
  final String? lastUpdateChangelog;
  final bool updateChangelogDismissed;
  final String? githubProxyUrl;

  const AppSettings({
    this.version = currentVersion,
    this.themeMode = ThemeMode.system,
    this.contentFont = const FontConfig(),
    this.uiFont = const FontConfig(),
    this.autoLoadOnScroll = true,
    this.showImageInThread = true,
    this.showLineBreakIndicator = true,
    this.threadPreloadDistance = 240.0,
    this.previewMaxLines = 10,
    this.enableDebugLog = false,
    this.threadCacheTtlMinutes = 5,
    this.databaseDirectory,
    this.downloadDirectory,
    this.shortcuts = defaultShortcuts,
    this.sidebarWidth,
    this.threadLeftMargin,
    this.autoCheckUpdate = true,
    this.lastUpdateCheckAt,
    this.lastUpdatedVersion,
    this.lastUpdateChangelog,
    this.updateChangelogDismissed = false,
    this.githubProxyUrl,
  });

  AppSettings copyWith({
    int? version,
    ThemeMode? themeMode,
    FontConfig? contentFont,
    FontConfig? uiFont,
    bool? autoLoadOnScroll,
    bool? showImageInThread,
    bool? showLineBreakIndicator,
    double? threadPreloadDistance,
    int? previewMaxLines,
    bool? enableDebugLog,
    int? threadCacheTtlMinutes,
    Object? databaseDirectory = _unset,
    Object? downloadDirectory = _unset,
    Map<String, String>? shortcuts,
    Object? sidebarWidth = _unset,
    Object? threadLeftMargin = _unset,
    bool? autoCheckUpdate,
    Object? lastUpdateCheckAt = _unset,
    Object? lastUpdatedVersion = _unset,
    Object? lastUpdateChangelog = _unset,
    bool? updateChangelogDismissed,
    Object? githubProxyUrl = _unset,
  }) =>
      AppSettings(
        version: version ?? this.version,
        themeMode: themeMode ?? this.themeMode,
        contentFont: contentFont ?? this.contentFont,
        uiFont: uiFont ?? this.uiFont,
        autoLoadOnScroll: autoLoadOnScroll ?? this.autoLoadOnScroll,
        showImageInThread: showImageInThread ?? this.showImageInThread,
        showLineBreakIndicator: showLineBreakIndicator ?? this.showLineBreakIndicator,
        threadPreloadDistance: threadPreloadDistance ?? this.threadPreloadDistance,
        previewMaxLines: previewMaxLines ?? this.previewMaxLines,
        enableDebugLog: enableDebugLog ?? this.enableDebugLog,
        threadCacheTtlMinutes: threadCacheTtlMinutes ?? this.threadCacheTtlMinutes,
        databaseDirectory: identical(databaseDirectory, _unset)
            ? this.databaseDirectory
            : databaseDirectory as String?,
        downloadDirectory: identical(downloadDirectory, _unset)
            ? this.downloadDirectory
            : downloadDirectory as String?,
        shortcuts: shortcuts ?? this.shortcuts,
        sidebarWidth: identical(sidebarWidth, _unset)
            ? this.sidebarWidth
            : sidebarWidth as double?,
        threadLeftMargin: identical(threadLeftMargin, _unset)
            ? this.threadLeftMargin
            : threadLeftMargin as double?,
        autoCheckUpdate: autoCheckUpdate ?? this.autoCheckUpdate,
        lastUpdateCheckAt: identical(lastUpdateCheckAt, _unset)
            ? this.lastUpdateCheckAt
            : lastUpdateCheckAt as DateTime?,
        lastUpdatedVersion: identical(lastUpdatedVersion, _unset)
            ? this.lastUpdatedVersion
            : lastUpdatedVersion as String?,
        lastUpdateChangelog: identical(lastUpdateChangelog, _unset)
            ? this.lastUpdateChangelog
            : lastUpdateChangelog as String?,
        updateChangelogDismissed:
            updateChangelogDismissed ?? this.updateChangelogDismissed,
        githubProxyUrl: identical(githubProxyUrl, _unset)
            ? this.githubProxyUrl
            : githubProxyUrl as String?,
      );

  Map<String, dynamic> toJson() => {
        'version': version,
        'themeMode': switch (themeMode) {
          ThemeMode.light => 'light',
          ThemeMode.dark => 'dark',
          _ => 'system',
        },
        'contentFont': contentFont.toJson(),
        'uiFont': uiFont.toJson(),
        'autoLoadOnScroll': autoLoadOnScroll,
        'showImageInThread': showImageInThread,
        'showLineBreakIndicator': showLineBreakIndicator,
        'threadPreloadDistance': threadPreloadDistance,
        'previewMaxLines': previewMaxLines,
        'enableDebugLog': enableDebugLog,
        'threadCacheTtlMinutes': threadCacheTtlMinutes,
        'databaseDirectory': databaseDirectory,
        'downloadDirectory': downloadDirectory,
        'shortcuts': shortcuts,
        'sidebarWidth': sidebarWidth,
        'threadLeftMargin': threadLeftMargin,
        'autoCheckUpdate': autoCheckUpdate,
        'lastUpdateCheckAt': lastUpdateCheckAt?.millisecondsSinceEpoch,
        'lastUpdatedVersion': lastUpdatedVersion,
        'lastUpdateChangelog': lastUpdateChangelog,
        'updateChangelogDismissed': updateChangelogDismissed,
        'githubProxyUrl': githubProxyUrl,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    FontConfig parseFont(dynamic v) {
      if (v is Map<String, dynamic>) return FontConfig.fromJson(v);
      return FontConfig();
    }

    return AppSettings(
      version: (json['version'] as num?)?.toInt() ?? currentVersion,
      themeMode: switch (json['themeMode']) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      contentFont: parseFont(json['contentFont']),
      uiFont: parseFont(json['uiFont']),
      autoLoadOnScroll: json['autoLoadOnScroll'] as bool? ?? true,
      showImageInThread: json['showImageInThread'] as bool? ?? true,
      showLineBreakIndicator: json['showLineBreakIndicator'] as bool? ?? true,
      threadPreloadDistance:
          (json['threadPreloadDistance'] as num?)?.toDouble() ?? 240.0,
      previewMaxLines: (json['previewMaxLines'] as num?)?.toInt() ?? 10,
      enableDebugLog: json['enableDebugLog'] as bool? ?? false,
      threadCacheTtlMinutes:
          (json['threadCacheTtlMinutes'] as num?)?.toInt() ?? 5,
      databaseDirectory: json['databaseDirectory'] as String?,
      downloadDirectory: json['downloadDirectory'] as String?,
      shortcuts: {
        ...defaultShortcuts,
        ...?((json['shortcuts'] as Map<String, dynamic>?)
            ?.map((k, v) => MapEntry(k, v.toString()))),
      },
      sidebarWidth: (json['sidebarWidth'] as num?)?.toDouble(),
      threadLeftMargin: (json['threadLeftMargin'] as num?)?.toDouble(),
      autoCheckUpdate: json['autoCheckUpdate'] as bool? ?? true,
      lastUpdateCheckAt: json['lastUpdateCheckAt'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              (json['lastUpdateCheckAt'] as num).toInt()),
      lastUpdatedVersion: json['lastUpdatedVersion'] as String?,
      lastUpdateChangelog: json['lastUpdateChangelog'] as String?,
      updateChangelogDismissed:
          json['updateChangelogDismissed'] as bool? ?? false,
      githubProxyUrl: json['githubProxyUrl'] as String?,
    );
  }

  String toJsonString() =>
      const JsonEncoder.withIndent('  ').convert(toJson());

  factory AppSettings.fromJsonString(String s) {
    try {
      final decoded = jsonDecode(s) as Map<String, dynamic>;
      return AppSettings.fromJson(decoded);
    } catch (_) {
      return const AppSettings();
    }
  }
}
