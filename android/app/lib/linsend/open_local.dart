import 'dart:io';

import 'package:localsend_app/util/native/channel/android_channel.dart';

/// 把一条消息 / 一条接收记录里保存的路径解析成「真正能打开」的位置；解析不出来时返回 null。
///
/// 为什么要这一层兜底（而不是直接 `File(path).existsSync()`）：
/// - Android 13+ 用系统选图器（photo picker）选出来的图片，路径是 `content://media/...`，
///   这种 URI 永远通不过 existsSync，但它本身是可以直接交给系统的；
/// - core 在 SAF / 文件描述符模式下收文件时，落盘结果不一定有可直接访问的绝对路径；
/// - 用户可能在文件管理器里把接收目录的文件挪走或改名，这时按文件名在接收目录里再找一次
///   比直接报「位置已失效」有用得多。
Future<String?> resolveOpenablePath(
  String? raw, {
  String? fileName,
  List<String?> searchDirs = const [],
}) async {
  final trimmed = raw?.trim();
  if (trimmed != null && trimmed.isNotEmpty) {
    // content:// / file:// 都直接放行（file:// 先转成普通路径再校验）
    if (trimmed.startsWith('content://')) {
      if (Platform.isAndroid) {
        if (await contentUriExistsAndroid(uri: trimmed)) return trimmed;
      } else {
        return trimmed;
      }
    }
    var candidate = trimmed;
    if (trimmed.startsWith('file://')) {
      try {
        candidate = Uri.parse(trimmed).toFilePath();
      } catch (_) {
        candidate = trimmed.substring('file://'.length);
      }
    }
    if (File(candidate).existsSync()) {
      return candidate;
    }
    if (Directory(candidate).existsSync()) {
      return candidate;
    }
  }

  // 路径不可用时，按文件名去接收目录里兜底找同名文件
  final fallbackName = (fileName != null && fileName.trim().isNotEmpty)
      ? fileName.trim()
      : _basename(trimmed);
  if (fallbackName == null || fallbackName.isEmpty) {
    return null;
  }

  for (final dir in searchDirs) {
    if (dir == null || dir.trim().isEmpty) continue;
    final base = dir.trim().replaceAll(RegExp(r'[/\\]+$'), '');
    final file = File('$base/$fallbackName');
    if (file.existsSync()) return file.path;
    final nested = File('$base/LanShare/$fallbackName');
    if (nested.existsSync()) return nested.path;
  }
  return null;
}

String? _basename(String? path) {
  if (path == null) return null;
  final parts = path.split(RegExp(r'[/\\]'));
  if (parts.isEmpty) return path;
  final last = parts.last;
  return last.isEmpty ? null : last;
}
