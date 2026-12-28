import 'package:flutter/widgets.dart';
import 'package:localsend_app/linsend/ls_style.dart';

/// Lightweight localization for the LanShare-specific screens. Upstream pages
/// use slang; these newer custom strings only need a two-language lookup.
bool isLsEnglish(BuildContext context) {
  final locale = Localizations.maybeLocaleOf(context);
  return locale != null && locale.languageCode == 'en';
}

String lsT(BuildContext context, String zh, String en) => isLsEnglish(context) ? en : zh;

String lsSkinLabel(LsSkin skin, bool english) {
  if (!english) return skin.label;
  return switch (skin) {
    LsSkin.violet => 'Violet',
    LsSkin.ocean => 'Ocean',
    LsSkin.amber => 'Amber',
    LsSkin.graphite => 'Graphite',
    LsSkin.aurora => 'Aurora Glass',
    LsSkin.neon => 'Neon HUD',
    LsSkin.pixel => 'Pixel Telegram',
    LsSkin.holo => 'Holo Y2K',
    LsSkin.xuan => 'Xuan Paper',
    LsSkin.mist => 'Soft Mist',
    LsSkin.obsidian => 'Obsidian Gold',
    LsSkin.abyss => 'Abyss Glow',
    LsSkin.m3 => 'Misty M3',
  };
}

String lsSkinDesc(LsSkin skin, bool english) {
  if (!english) return skin.desc;
  return switch (skin) {
    LsSkin.violet => 'Default violet gradient',
    LsSkin.ocean => 'Calm cyan to blue',
    LsSkin.amber => 'Warm orange to gold',
    LsSkin.graphite => 'Near monochrome, hierarchy only',
    LsSkin.aurora => 'Light · aurora glass · liquid progress',
    LsSkin.neon => 'Dark · radar sweep · LED progress',
    LsSkin.pixel => 'Paper · pixel type · postmarks',
    LsSkin.holo => 'Lilac · chrome · holographic shine',
    LsSkin.xuan => 'Eastern minimal · rice paper and cinnabar',
    LsSkin.mist => 'Soft light · mist blue and cotton white',
    LsSkin.obsidian => 'Premium dark · obsidian and gold',
    LsSkin.abyss => 'Deep sea · bioluminescent teal',
    LsSkin.m3 => 'Fresh Material 3 · misty blue and rounded spacing',
  };
}
