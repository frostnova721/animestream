import 'package:animestream/ui/theme/types.dart';
import 'package:flutter/material.dart';

/// Calm sage green theme on warm paper (light) and deep moss (dark).
class Matcha implements ThemeItem {
  @override
  int get id => 13;

  @override
  bool get dev => false;

  @override
  AnimeStreamTheme get lightVariant => AnimeStreamTheme(
        accentColor: Color(0xFF4F772D),
        backgroundColor: Color(0xFFF5F7F0),
        backgroundSubColor: Color(0xFFE0E7D5),
        textMainColor: Color(0xFF1E261A),
        textSubColor: Color(0xFF53614A),
        modalSheetBackgroundColor: Color(0xFFECF1E3),
        onAccent: Colors.white,
      );

  @override
  String get name => "Matcha";

  @override
  AnimeStreamTheme get theme => AnimeStreamTheme(
        accentColor: Color(0xFF9FC87E),
        backgroundColor: Color(0xFF151914),
        backgroundSubColor: Color(0xFF21281F),
        textMainColor: Color(0xFFEDF2E9),
        textSubColor: Color(0xFFA2AF9B),
        modalSheetBackgroundColor: Color(0xFF1B211A),
        onAccent: Color(0xFF182214),
      );
}
