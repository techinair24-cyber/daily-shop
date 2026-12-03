import 'package:flutter/material.dart';

class AppPalette {
  const AppPalette._();

  static const background = Color(0xFFF4F6FB);
  static const backgroundTint = Color(0xFFEFF3FB);
  static const surface = Colors.white;
  static const surfaceMuted = Color(0xFFF8FAFD);
  static const surfaceAccent = Color(0xFFF1F5FF);
  static const ink = Color(0xFF162033);
  static const muted = Color(0xFF697386);
  static const mutedSoft = Color(0xFF8A93A5);
  static const line = Color(0xFFE4E9F1);
  static const primary = Color(0xFF165DFF);
  static const primaryDark = Color(0xFF103F9B);
  static const primarySoft = Color(0xFFEAF2FF);
  static const accent = Color(0xFFF57C00);
  static const accentSoft = Color(0xFFFFF1E2);
  static const success = Color(0xFF2E7D32);
  static const successSoft = Color(0xFFEAF6EC);
  static const danger = Color(0xFFD14343);
  static const warning = Color(0xFFB26A00);
  static const heroTop = Color(0xFF102449);
  static const heroBottom = Color(0xFF1A56D6);

  static const primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [heroTop, heroBottom],
  );

  static const accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFF9A1F), Color(0xFFF26B00)],
  );

  static const successGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF2C8B54), Color(0xFF155D39)],
  );

  static const softShadow = <BoxShadow>[
    BoxShadow(
      color: Color(0x12101828),
      blurRadius: 24,
      offset: Offset(0, 12),
    ),
  ];

  static const panelShadow = <BoxShadow>[
    BoxShadow(
      color: Color(0x0D101828),
      blurRadius: 18,
      offset: Offset(0, 8),
    ),
  ];
}
