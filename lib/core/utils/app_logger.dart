import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// Lightweight development-only logger.
///
/// Never pass sensitive values (passwords, OTPs, tokens, API keys) to this
/// logger — even in debug builds.
abstract final class AppLogger {
  static void debug(String message) => _log(message, level: 500);

  static void info(String message) => _log(message, level: 800);

  static void warning(String message) => _log(message, level: 900);

  static void error(String message, [Object? error, StackTrace? stackTrace]) {
    _log(message, level: 1000, error: error, stackTrace: stackTrace);
  }

  static void _log(
    String message, {
    required int level,
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!kDebugMode) return;
    developer.log(
      message,
      name: 'EYYE24',
      level: level,
      error: error,
      stackTrace: stackTrace,
    );
  }
}
