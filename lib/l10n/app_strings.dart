import 'package:flutter/widgets.dart';

import 'translations/ta.dart';
import 'translations/hi.dart';
import 'translations/si.dart';
import 'translations/ar.dart';
import 'translations/zh.dart';
import 'translations/ur.dart';
import 'translations/ml.dart';

/// In-app translation table.
///
/// Keys are the English source strings themselves, so a call site that has no
/// translation yet keeps rendering the English text (the lookup falls back to
/// the key). Migrate a screen by wrapping its strings in
/// `AppStrings.trOf(context, '...')` and adding entries to [_tables] for the
/// languages that need them.
///
/// The widget is installed once by `MaterialApp.builder` in `main.dart`, so
/// every route — pushed on top of the app's navigator — sits below it.
class AppStrings extends InheritedWidget {
  const AppStrings({
    super.key,
    required this.languageCode,
    required super.child,
  });

  /// The active two-letter language code (from `LocaleService`).
  final String languageCode;

  /// Translates [key] for this scope's language.
  String tr(String key) => translate(languageCode, key);

  /// Look up [key] for [languageCode]; returns [key] itself when no table
  /// entry exists (English source text doubles as the fallback).
  static String translate(String languageCode, String key) =>
      _tables[languageCode]?[key] ?? key;

  /// Build-method helper: reads the nearest [AppStrings] scope, or falls back
  /// to English when the tree has none (widget tests pump bare `MaterialApp`s).
  static String trOf(BuildContext context, String key) {
    final AppStrings? scope = context
        .dependOnInheritedWidgetOfExactType<AppStrings>();
    return scope?.tr(key) ?? key;
  }

  @override
  bool updateShouldNotify(AppStrings oldWidget) =>
      languageCode != oldWidget.languageCode;

  static const Map<String, Map<String, String>>
  _tables = <String, Map<String, String>>{
    'ta': taStrings,
    'hi': hiStrings,
    'si': siStrings,
    'ar': arStrings,
    'zh': zhStrings,
    'ur': urStrings,
    'ml': mlStrings
  };
}
