import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 主题包（配色）单独存一个 key，不去动 LocalSend 那套带版本迁移的 Settings 结构，
/// 这样不会破坏 `settings_state.mapper.dart` 生成代码。
final lsSkinProvider = NotifierProvider<LsSkinService, LsSkin>((ref) => LsSkinService());

class LsSkinService extends PureNotifier<LsSkin> {
  static const _key = 'lansend.themeSkin';

  @override
  LsSkin init() {
    // ignore: discarded_futures
    _restore();
    return LsSkin.violet;
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString(_key);
      if (name == null) return;
      final found = LsSkin.values.where((e) => e.name == name).firstOrNull;
      if (found == null || found == state) return;
      state = found;
    } catch (e) {
      debugPrint('LanSend skin restore failed: $e');
    }
  }

  Future<void> set(LsSkin skin) async {
    if (skin == state) return;
    state = skin;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, skin.name);
    } catch (e) {
      debugPrint('LanSend skin save failed: $e');
    }
  }
}
