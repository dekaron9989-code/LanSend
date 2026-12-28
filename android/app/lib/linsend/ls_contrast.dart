import 'dart:math' as math;

/// WCAG 2.x relative luminance for an opaque ARGB color.
double relativeLuminance(int argb) {
  double channel(int shift) {
    final srgb = ((argb >> shift) & 0xFF) / 255.0;
    return srgb <= 0.04045 ? srgb / 12.92 : math.pow((srgb + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0);
}

/// WCAG contrast ratio in the range 1..21.
double contrastRatio(int foreground, int background) {
  final a = relativeLuminance(foreground);
  final b = relativeLuminance(background);
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}
