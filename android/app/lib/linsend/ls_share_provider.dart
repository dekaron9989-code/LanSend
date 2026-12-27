import 'package:localsend_app/model/cross_file.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// 系统「分享到 LanShare」进来的文件先暂存在这里：
/// 用户回到会话首页、点哪台设备，就把这批文件直接发给它。
final lsPendingShareProvider = StateProvider<List<CrossFile>>((ref) => const [], debugLabel: 'lsPendingShareProvider');
