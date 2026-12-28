import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum LsTransparency { solid, glass, frosted }
enum LsBubbleStyle { theme, rounded, compact, classic }
enum LsMotionLevel { off, subtle, full }

/// Small, persistent personalization layer. It is intentionally additive:
/// default values preserve every existing skin pixel-for-pixel.
class LsPersonalization extends ChangeNotifier {
  LsPersonalization._();

  static final LsPersonalization instance = LsPersonalization._();
  static const _key = 'ls.personalization.v1';

  Color? accent;
  LsTransparency transparency = LsTransparency.solid;
  bool compactDensity = false;
  LsBubbleStyle bubbleStyle = LsBubbleStyle.theme;
  LsMotionLevel motionLevel = LsMotionLevel.full;
  String? wallpaperPath;
  double wallpaperOpacity = 0.24;
  bool highContrast = false;
  bool haptics = true;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return;
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final accentValue = (map['accent'] as num?)?.toInt();
      accent = accentValue == null ? null : Color(accentValue);
      transparency = _byName(LsTransparency.values, map['transparency'], LsTransparency.solid);
      compactDensity = map['compact'] == true;
      bubbleStyle = _byName(LsBubbleStyle.values, map['bubble'], LsBubbleStyle.theme);
      motionLevel = _byName(LsMotionLevel.values, map['motion'], LsMotionLevel.full);
      wallpaperPath = map['wallpaper'] as String?;
      wallpaperOpacity = ((map['wallpaperOpacity'] as num?)?.toDouble() ?? 0.24).clamp(0.06, 0.55);
      highContrast = map['highContrast'] == true;
      haptics = map['haptics'] != false;
    } catch (_) {
      // A damaged or older preference record falls back to visual defaults.
    }
    notifyListeners();
  }

  T _byName<T extends Enum>(List<T> values, Object? raw, T fallback) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return fallback;
  }

  Future<void> _save() async {
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          'accent': accent?.toARGB32(),
          'transparency': transparency.name,
          'compact': compactDensity,
          'bubble': bubbleStyle.name,
          'motion': motionLevel.name,
          'wallpaper': wallpaperPath,
          'wallpaperOpacity': wallpaperOpacity,
          'highContrast': highContrast,
          'haptics': haptics,
        }),
      );
    } catch (_) {
      // Visual preferences are best-effort; never interrupt a transfer.
    }
  }

  Future<void> reset() async {
    accent = null;
    transparency = LsTransparency.solid;
    compactDensity = false;
    bubbleStyle = LsBubbleStyle.theme;
    motionLevel = LsMotionLevel.full;
    wallpaperPath = null;
    wallpaperOpacity = 0.24;
    highContrast = false;
    haptics = true;
    await _save();
  }

  Future<void> patch({
    Color? accent,
    bool clearAccent = false,
    LsTransparency? transparency,
    bool? compactDensity,
    LsBubbleStyle? bubbleStyle,
    LsMotionLevel? motionLevel,
    String? wallpaperPath,
    bool clearWallpaper = false,
    double? wallpaperOpacity,
    bool? highContrast,
    bool? haptics,
  }) async {
    if (clearAccent) this.accent = null;
    if (accent != null) this.accent = accent;
    if (transparency != null) this.transparency = transparency;
    if (compactDensity != null) this.compactDensity = compactDensity;
    if (bubbleStyle != null) this.bubbleStyle = bubbleStyle;
    if (motionLevel != null) this.motionLevel = motionLevel;
    if (clearWallpaper) this.wallpaperPath = null;
    if (wallpaperPath != null) this.wallpaperPath = wallpaperPath;
    if (wallpaperOpacity != null) this.wallpaperOpacity = wallpaperOpacity.clamp(0.06, 0.55);
    if (highContrast != null) this.highContrast = highContrast;
    if (haptics != null) this.haptics = haptics;
    await _save();
  }
}

class LsPersonalizationScope extends InheritedNotifier<LsPersonalization> {
  const LsPersonalizationScope({super.key, required super.notifier, required super.child});

  static LsPersonalization of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<LsPersonalizationScope>()?.notifier ?? LsPersonalization.instance;
  }
}
