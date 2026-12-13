import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../core/campus_service_route.dart';
import 'academic_schedule_api_client.dart';
import 'http_timeout.dart';

/// Raised when undergraduate academic requests (`jwxt.shu.edu.cn`) fail at the
/// transport layer (timeout, DNS, TCP connect, TLS, or HTTP connection error).
///
/// Extends [AcademicApiException] so repository and UI layers preserve the
/// actionable campus-network guidance instead of collapsing it into a generic
/// "try again later" fallback.
class AcademicNetworkException extends AcademicApiException {
  const AcademicNetworkException(
    super.message, {
    required this.isTimeout,
    this.transport = CampusTransport.direct,
    this.cause,
  });

  final bool isTimeout;
  final CampusTransport transport;
  final Object? cause;

  static String messageFor({
    required bool isTimeout,
    CampusTransport transport = CampusTransport.direct,
    bool webVpnSupported = false,
    bool webVpnEnabled = false,
    bool webVpnUnavailable = false,
  }) {
    if (transport == CampusTransport.webVpn) {
      if (webVpnUnavailable) {
        return 'WebVPN 服务暂时不可用，请连接校园网或学校 VPN 后重试';
      }
      return isTimeout
          ? '通过 WebVPN 连接教务系统超时，请连接校园网或学校 VPN 后重试'
          : '通过 WebVPN 访问教务系统失败，请连接校园网或学校 VPN 后重试';
    }
    final prefix = isTimeout ? '连接教务系统超时' : '无法连接教务系统';
    if (webVpnSupported && !webVpnEnabled && !webVpnUnavailable) {
      return '$prefix，请连接校园网、学校 VPN，或开启 WebVPN 后重试';
    }
    return '$prefix，请连接校园网或学校 VPN 后重试';
  }

  static String pausedDiscoveryMessageFor(
    AcademicNetworkException error, {
    bool webVpnSupported = true,
    bool webVpnEnabled = false,
    bool webVpnUnavailable = false,
  }) {
    if (error.transport == CampusTransport.webVpn) {
      if (webVpnUnavailable) {
        return 'WebVPN 服务暂时不可用，查找已暂停，请连接校园网或学校 VPN 后重试';
      }
      return error.isTimeout
          ? '通过 WebVPN 连接教务系统超时，查找已暂停，请连接校园网或学校 VPN 后重试'
          : '通过 WebVPN 访问教务系统失败，查找已暂停，请连接校园网或学校 VPN 后重试';
    }
    final prefix = error.isTimeout ? '连接教务系统超时，查找已暂停' : '无法连接教务系统，查找已暂停';
    if (webVpnSupported && !webVpnEnabled && !webVpnUnavailable) {
      return '$prefix，请连接校园网、学校 VPN，或开启 WebVPN 后重试';
    }
    return '$prefix，请连接校园网或学校 VPN 后重试';
  }
}

/// Runs a `jwxt` HTTP request with a bounded timeout and converts transport
/// failures into [AcademicNetworkException] without touching non-network
/// business/auth exceptions.
Future<T> runAcademicNetworkRequest<T>(
  Future<T> Function() operation, {
  Duration timeout = HttpTimeout.normal,
  CampusTransport transport = CampusTransport.direct,
  bool webVpnSupported = false,
  bool webVpnEnabled = false,
  bool webVpnUnavailable = false,
}) async {
  try {
    return await operation().timeout(timeout);
  } on AcademicApiException {
    rethrow;
  } on TimeoutException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      AcademicNetworkException(
        AcademicNetworkException.messageFor(
          isTimeout: true,
          transport: transport,
          webVpnSupported: webVpnSupported,
          webVpnEnabled: webVpnEnabled,
          webVpnUnavailable: webVpnUnavailable,
        ),
        isTimeout: true,
        transport: transport,
        cause: error,
      ),
      stackTrace,
    );
  } on SocketException catch (error, stackTrace) {
    final isTimeout = _looksLikeConnectTimeout(error);
    Error.throwWithStackTrace(
      AcademicNetworkException(
        AcademicNetworkException.messageFor(
          isTimeout: isTimeout,
          transport: transport,
          webVpnSupported: webVpnSupported,
          webVpnEnabled: webVpnEnabled,
          webVpnUnavailable: webVpnUnavailable,
        ),
        isTimeout: isTimeout,
        transport: transport,
        cause: error,
      ),
      stackTrace,
    );
  } on TlsException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      AcademicNetworkException(
        AcademicNetworkException.messageFor(
          isTimeout: false,
          transport: transport,
          webVpnSupported: webVpnSupported,
          webVpnEnabled: webVpnEnabled,
          webVpnUnavailable: webVpnUnavailable,
        ),
        isTimeout: false,
        transport: transport,
        cause: error,
      ),
      stackTrace,
    );
  } on HttpException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      AcademicNetworkException(
        AcademicNetworkException.messageFor(
          isTimeout: false,
          transport: transport,
          webVpnSupported: webVpnSupported,
          webVpnEnabled: webVpnEnabled,
          webVpnUnavailable: webVpnUnavailable,
        ),
        isTimeout: false,
        transport: transport,
        cause: error,
      ),
      stackTrace,
    );
  } on http.ClientException catch (error, stackTrace) {
    final isTimeout = error.message.toLowerCase().contains('timed out');
    Error.throwWithStackTrace(
      AcademicNetworkException(
        AcademicNetworkException.messageFor(
          isTimeout: isTimeout,
          transport: transport,
          webVpnSupported: webVpnSupported,
          webVpnEnabled: webVpnEnabled,
          webVpnUnavailable: webVpnUnavailable,
        ),
        isTimeout: isTimeout,
        transport: transport,
        cause: error,
      ),
      stackTrace,
    );
  }
}

bool _looksLikeConnectTimeout(SocketException error) {
  final text = '${error.message} ${error.osError?.message ?? ''}'.toLowerCase();
  return text.contains('timed out') || text.contains('timeout');
}
