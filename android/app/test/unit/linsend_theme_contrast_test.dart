import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/linsend/ls_contrast.dart';
import 'package:localsend_app/linsend/ls_style.dart';

void main() {
  final coreThemes = <String, LsColor>{
    'violet light': LsColor.violetLight,
    'violet dark': LsColor.violetDark,
    'ocean light': LsColor.oceanLight,
    'ocean dark': LsColor.oceanDark,
    'amber light': LsColor.amberLight,
    'amber dark': LsColor.amberDark,
    'graphite light': LsColor.graphiteLight,
    'graphite dark': LsColor.graphiteDark,
  };

  for (final entry in coreThemes.entries) {
    final name = entry.key;
    final theme = entry.value;

    test('$name: body and secondary text meet WCAG AA 4.5:1', () {
      for (final background in [theme.bg, theme.surface, theme.surfaceAlt]) {
        expect(contrastRatio(theme.text.toARGB32(), background.toARGB32()), greaterThanOrEqualTo(4.5), reason: '$name body text');
        expect(contrastRatio(theme.textDim.toARGB32(), background.toARGB32()), greaterThanOrEqualTo(4.5), reason: '$name secondary text');
      }
      expect(contrastRatio(theme.text.toARGB32(), theme.bubbleIn.toARGB32()), greaterThanOrEqualTo(4.5), reason: '$name incoming bubble');
    });

    test('$name: outgoing bubbles and accent remain readable', () {
      for (final endpoint in theme.bubbleOut) {
        expect(
          contrastRatio(theme.bubbleOutText.toARGB32(), endpoint.toARGB32()),
          greaterThanOrEqualTo(4.5),
          reason: '$name outgoing bubble endpoint',
        );
      }
      for (final background in [theme.bg, theme.surface]) {
        expect(contrastRatio(theme.accent.toARGB32(), background.toARGB32()), greaterThanOrEqualTo(4.5), reason: '$name accent');
      }
    });
  }
}
