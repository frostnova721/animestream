import 'package:animestream/ui/theme/types.dart';
import 'package:flutter/material.dart';

/// Crisp winter theme with glacial blue accents on frost (light) and polar night (dark).
class Winter implements ThemeItem {
  @override
  int get id => 14;

  @override
  bool get dev => false;

  @override
  AnimeStreamTheme get lightVariant => AnimeStreamTheme(
        accentColor: Color(0xFF0284C7),
        backgroundColor: Color(0xFFF2F8FB),
        backgroundSubColor: Color(0xFFD9EAF2),
        textMainColor: Color(0xFF0C1E28),
        textSubColor: Color(0xFF476270),
        modalSheetBackgroundColor: Color(0xFFE6F2F8),
        onAccent: Colors.white,
      );

  @override
  String get name => "Winter";

  @override
  AnimeStreamTheme get theme => AnimeStreamTheme(
        accentColor: Color(0xFF7DD3FC),
        backgroundColor: Color(0xFF11161A),
        backgroundSubColor: Color(0xFF1D252C),
        textMainColor: Color(0xFFEBF4F8),
        textSubColor: Color(0xFF9AB0BD),
        modalSheetBackgroundColor: Color(0xFF171E24),
        onAccent: Color(0xFF08202B),
      );
}
