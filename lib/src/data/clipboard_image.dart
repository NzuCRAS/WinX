import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

/// Supported image file extensions for composer attachments.
const Set<String> kSupportedImageExtensions = {
  'png',
  'jpg',
  'jpeg',
  'webp',
  'bmp',
  'gif',
};

/// Returns true iff [path] has a supported image file extension
/// (case-insensitive).
bool isSupportedImagePath(String path) {
  final ext = p.extension(path).toLowerCase();
  if (ext.isEmpty) return false;
  final withoutDot = ext.startsWith('.') ? ext.substring(1) : ext;
  return kSupportedImageExtensions.contains(withoutDot);
}

/// Reads an image from the Windows clipboard.
///
/// - If the clipboard contains a bitmap image, saves it as PNG in the system
///   temp directory and returns its path.
/// - Else if the clipboard contains a file drop list, returns the first
///   existing file matching [kSupportedImageExtensions].
/// - Returns `null` on non-Windows platforms, timeout, error, or when no
///   supported image is available.
Future<String?> readClipboardImagePath() async {
  if (!Platform.isWindows) return null;

  const script = r'''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$exts = @('.png', '.jpg', '.jpeg', '.webp', '.bmp', '.gif')
if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
    $img = [System.Windows.Forms.Clipboard]::GetImage()
    if ($null -ne $img) {
        try {
            $stamp = Get-Date -Format 'yyyyMMddHHmmssfff'
            $path = Join-Path $env:TEMP ("winx_clip_" + $stamp + ".png")
            $img.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
            Write-Output ("IMG:" + $path)
            exit 0
        } finally {
            $img.Dispose()
        }
    }
}
if ([System.Windows.Forms.Clipboard]::ContainsFileDropList()) {
    $files = [System.Windows.Forms.Clipboard]::GetFileDropList()
    foreach ($f in $files) {
        if ([System.IO.File]::Exists($f)) {
            $ext = [System.IO.Path]::GetExtension($f).ToLowerInvariant()
            if ($exts -contains $ext) {
                Write-Output ("FILE:" + $f)
                exit 0
            }
        }
    }
}
Write-Output "NONE"
''';

  try {
    final result = await Process.run(
      'powershell.exe',
      const ['-NoProfile', '-NonInteractive', '-STA', '-Command', script],
    ).timeout(const Duration(seconds: 5));

    if (result.exitCode != 0) return null;
    final stdoutText = result.stdout.toString();
    for (final rawLine in stdoutText.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      String? candidate;
      if (line.startsWith('IMG:')) {
        candidate = line.substring(4).trim();
      } else if (line.startsWith('FILE:')) {
        candidate = line.substring(5).trim();
      }
      if (candidate != null && candidate.isNotEmpty) {
        if (File(candidate).existsSync()) {
          return candidate;
        }
      }
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// Attempts to paste an image from the clipboard and invoke [onImagePicked].
///
/// Shows a brief SnackBar feedback. When [silentIfEmpty] is true, no message
/// is shown if the clipboard does not contain an image.
Future<bool> pasteImageFromClipboard({
  required BuildContext context,
  required void Function(String path) onImagePicked,
  bool silentIfEmpty = false,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final path = await readClipboardImagePath();
  if (path != null) {
    onImagePicked(path);
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('已粘贴图片'),
        duration: Duration(milliseconds: 1200),
      ),
    );
    return true;
  }
  if (!silentIfEmpty) {
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('剪贴板中没有可用图片'),
        duration: Duration(milliseconds: 1500),
      ),
    );
  }
  return false;
}
