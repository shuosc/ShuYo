import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shuyo/core/user_facing_exception.dart';
import 'package:shuyo/shared/user_error_message.dart';

void main() {
  group('UserErrorMessage.format', () {
    test('returns normalized message for UserFacingException', () {
      expect(
        UserErrorMessage.format(const UserMessageException('请先完成身份认证。')),
        '请先完成身份认证',
      );
      expect(
        UserErrorMessage.format(
          const UserMessageException(
            '每日 23:00–次日 07:00 空教室仅支持校内访问。请连接校园网后重试。',
          ),
        ),
        '每日 23:00–次日 07:00 空教室仅支持校内访问。请连接校园网后重试。',
      );
    });

    test('extracts Chinese timeout messages without Dart timeout prefix', () {
      expect(
        UserErrorMessage.format(
          TimeoutException('反馈提交超时，请稍后重试', const Duration(seconds: 10)),
        ),
        '反馈提交超时，请稍后重试',
      );
      expect(
        UserErrorMessage.format(
          TimeoutException('Future not completed', const Duration(seconds: 10)),
        ),
        '请求超时，请稍后重试',
      );
    });

    test('maps low-level network and TLS errors to user-facing Chinese', () {
      expect(
        UserErrorMessage.format(const SocketException('Failed host lookup')),
        '网络连接失败，请检查网络后重试',
      );
      expect(
        UserErrorMessage.format(http.ClientException('Connection closed')),
        '网络连接失败，请检查网络后重试',
      );
      expect(
        UserErrorMessage.format(const HandshakeException('CERT_ERROR')),
        '安全连接失败，请检查网络后重试',
      );
    });

    test('keeps Chinese FormatException messages and hides parser errors', () {
      expect(
        UserErrorMessage.format(const FormatException('名称不能为空或过长')),
        '名称不能为空或过长',
      );
      expect(
        UserErrorMessage.format(
          const FormatException('Unexpected character (at character 1)'),
        ),
        '操作失败，请稍后重试',
      );
    });

    test('falls back cleanly for internal Dart and platform errors', () {
      expect(
        UserErrorMessage.format(
          StateError('Bad internal state'),
          fallback: '保存失败，请稍后重试',
        ),
        '保存失败，请稍后重试',
      );
      expect(
        UserErrorMessage.format(
          PlatformException(code: 'ERR', message: 'native failure'),
          fallback: '设置保存失败，请稍后重试',
        ),
        '设置保存失败，请稍后重试',
      );
      expect(
        UserErrorMessage.format(
          Exception('raw exception'),
          fallback: '加载失败，请稍后重试',
        ),
        '加载失败，请稍后重试',
      );
    });
  });
}
