import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 主题包（配色 + 特效）统一存成一条版本化状态，不去动 LocalSend 那套带版本迁移的 Settings 结构，
/// 这样不会破坏 `settings_state.mapper.dart` 生成代码。
///
/// 存储格式：`lanshare.skinState.v2` = JSON `{"skin":"xuan","fx":true}`。
/// 皮肤用枚举名（不是下标）存，往后插主题不会错位；读失败回退默认并清掉坏值。
const _stateKey = 'lanshare.skinState.v2';
const _legacySkinKey = 'lansend.themeSkin';
const _legacyFxKey = 'lansend.fxMotion';

/// Theme and motion share one JSON blob. Serialising every read-modify-write
/// prevents one service from persisting a stale copy of the other's value.
Future<void> _ioQueue = Future<void>.value();

Future<T> _serialized<T>(Future<T> Function() action) {
  final completer = Completer<T>();
  _ioQueue = _ioQueue.then((_) async {
    try {
      completer.complete(await action());
    } catch (e, st) {
      completer.completeError(e, st);
    }
  });
  return completer.future;
}

final lsSkinProvider = NotifierProvider<LsSkinService, LsSkin>((ref) => LsSkinService());

class LsSkinService extends PureNotifier<LsSkin> {
  @override
  LsSkin init() {
    // ignore: discarded_futures
    _restore();
    return LsSkin.violet;
  }

  Future<void> _restore() => _serialized(_restoreLocked);

  Future<void> _restoreLocked() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_stateKey);
      if (raw != null) {
        final name = _field(raw, 'skin');
        final found = LsSkin.values.where((e) => e.name == name).firstOrNull;
        if (found != null && found != state) {
          state = found;
        }
        return;
      }
      // 老版本（1.5.x）的键：读一次就迁到新键
      final legacy = prefs.getString(_legacySkinKey);
      if (legacy != null) {
        final found = LsSkin.values.where((e) => e.name == legacy).firstOrNull;
        if (found != null && found != state) {
          state = found;
        }
        await _write(prefs);
      }
    } catch (e) {
      debugPrint('[skin][restore][E01] $e');
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_stateKey);
      } catch (_) {}
    }
  }

  Future<void> set(LsSkin skin) async {
    if (skin == state) return;
    state = skin;
    await _serialized(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await _write(prefs);
      } catch (e) {
        debugPrint('[skin:${skin.name}][save][E02] $e');
      }
    });
  }

  Future<void> _write(SharedPreferences prefs) async {
    final fx = prefs.getBool('lanshare.fxMotion') ?? prefs.getBool(_legacyFxKey) ?? true;
    await prefs.setString(_stateKey, '{"skin":"${state.name}","fx":$fx}');
  }
}

/// 主题动效总开关（极光流体 / 雷达扫描 / 像素纸屑 / 全息流光 / 呼吸光晕）。
/// 默认开启；低端机或省电场景可在设置页一键关掉，关掉后所有特效退化为静态形态。
/// 系统开启「移除动画」时由 main.dart 再叠一层强制关闭。
final lsFxProvider = NotifierProvider<LsFxService, bool>((ref) => LsFxService());

class LsFxService extends PureNotifier<bool> {
  @override
  bool init() {
    // ignore: discarded_futures
    _restore();
    return true;
  }

  Future<void> _restore() => _serialized(_restoreLocked);

  Future<void> _restoreLocked() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_stateKey);
      final v = raw != null ? _field(raw, 'fx') == 'true' : (prefs.getBool('lanshare.fxMotion') ?? prefs.getBool(_legacyFxKey));
      if (v == null || v == state) return;
      state = v;
    } catch (e) {
      debugPrint('[fx][restore][E03] $e');
    }
  }

  Future<void> set(bool value) async {
    if (value == state) return;
    state = value;
    await _serialized(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_stateKey);
        final skin = raw != null ? _field(raw, 'skin') : (prefs.getString(_legacySkinKey) ?? 'violet');
        await prefs.setString(_stateKey, '{"skin":"$skin","fx":$value}');
        await prefs.setBool('lanshare.fxMotion', value);
      } catch (e) {
        debugPrint('[fx:$value][save][E04] $e');
      }
    });
  }
}

/// 极简 JSON 取值：状态串只有两个固定字段，不引额外依赖。
String? _field(String raw, String key) {
  final m = RegExp('"$key"\\s*:\\s*"?([^",}]+)"?').firstMatch(raw);
  return m?.group(1)?.trim();
}
