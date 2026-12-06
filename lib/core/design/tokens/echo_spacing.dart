import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'echo_appearance.dart';

/// The 4dp-based spacing rhythm used throughout Echo.
@immutable
class EchoSpacing extends ThemeExtension<EchoSpacing> {
  const EchoSpacing({
    required this.xxs,
    required this.xs,
    required this.sm,
    required this.md,
    required this.lg,
    required this.xl,
    required this.xxl,
  });

  static const EchoSpacing standard = EchoSpacing(
    xxs: 4,
    xs: 8,
    sm: 12,
    md: 16,
    lg: 24,
    xl: 32,
    xxl: 48,
  );

  /// The spacing rhythm for one user-selected density.
  ///
  /// [EchoDensity.standard] returns the shipped [standard] instance.
  factory EchoSpacing.forDensity(EchoDensity density) {
    return switch (density) {
      EchoDensity.standard => standard,
      EchoDensity.compact => const EchoSpacing(
        xxs: 4,
        xs: 6,
        sm: 10,
        md: 14,
        lg: 20,
        xl: 28,
        xxl: 40,
      ),
      EchoDensity.comfortable => const EchoSpacing(
        xxs: 4,
        xs: 10,
        sm: 14,
        md: 20,
        lg: 28,
        xl: 40,
        xxl: 56,
      ),
    };
  }

  final double xxs;
  final double xs;
  final double sm;
  final double md;
  final double lg;
  final double xl;
  final double xxl;

  @override
  bool operator ==(Object other) =>
      other is EchoSpacing &&
      other.xxs == xxs &&
      other.xs == xs &&
      other.sm == sm &&
      other.md == md &&
      other.lg == lg &&
      other.xl == xl &&
      other.xxl == xxl;

  @override
  int get hashCode => Object.hash(xxs, xs, sm, md, lg, xl, xxl);

  @override
  EchoSpacing copyWith({
    double? xxs,
    double? xs,
    double? sm,
    double? md,
    double? lg,
    double? xl,
    double? xxl,
  }) {
    return EchoSpacing(
      xxs: xxs ?? this.xxs,
      xs: xs ?? this.xs,
      sm: sm ?? this.sm,
      md: md ?? this.md,
      lg: lg ?? this.lg,
      xl: xl ?? this.xl,
      xxl: xxl ?? this.xxl,
    );
  }

  @override
  EchoSpacing lerp(covariant EchoSpacing? other, double t) {
    if (other == null) {
      return this;
    }
    return EchoSpacing(
      xxs: lerpDouble(xxs, other.xxs, t)!,
      xs: lerpDouble(xs, other.xs, t)!,
      sm: lerpDouble(sm, other.sm, t)!,
      md: lerpDouble(md, other.md, t)!,
      lg: lerpDouble(lg, other.lg, t)!,
      xl: lerpDouble(xl, other.xl, t)!,
      xxl: lerpDouble(xxl, other.xxl, t)!,
    );
  }
}
