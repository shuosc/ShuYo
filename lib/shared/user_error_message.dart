import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../core/user_facing_exception.dart';

/// Converts arbitrary exceptions into calm, user-facing Chinese messages without
/// leaking raw Dart exception prefixes, stack fragments, or English network
/// errors into the UI.
class UserErrorMessage {
  const UserErrorMessage._();

  static final RegExp _cjkPattern = RegExp(r'[\u4e00-\u9fff]');

  static String format(
    Object error, {
    String fallback = '操作失败，请稍后重试',
  }) {
    if (error is UserFacingException) {
      return _normalize(error.message, fallback: fallback);
    }
    if (error is TimeoutException) {
      final detail = error.message;
      if (detail != null && _looksLikeUserChinese(detail)) {
        return _normalize(detail, fallback: fallback);
      }
      return '请求超时，请稍后重试';
    }
    if (error is HandshakeException || error is TlsException) {
      return '安全连接失败，请检查网络后重试';
    }
    if (error is SocketException ||
        error is HttpException ||
        error is http.ClientException) {
      return '网络连接失败，请检查网络后重试';
    }
    if (error is FormatException) {
      if (_looksLikeUserChinese(error.message)) {
        return _normalize(error.message, fallback: fallback);
      }
      return fallback;
    }
    if (error is PlatformException ||
        error is FileSystemException ||
        error is StateError ||
        error is ArgumentError) {
      return fallback;
    }
    return fallback;
  }

  static bool _looksLikeUserChinese(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed.length > 120) {
      return false;
    }
    if (trimmed.contains('\n')) {
      return false;
    }
    return _cjkPattern.hasMatch(trimmed);
  }

  /// Keeps terminal periods on multi-sentence messages and strips a lone
  /// trailing period on single-sentence messages to match the copywriting guide.
  static String _normalize(String raw, {required String fallback}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return fallback;
    }
    if (trimmed.endsWith('。')) {
      final body = trimmed.substring(0, trimmed.length - 1);
      if (!body.contains('。') &&
          !body.contains('？') &&
          !body.contains('！') &&
          !body.contains('\n')) {
        return body;
      }
    }
    return trimmed;
  }
}
