enum ClassroomAccessMode { direct, webVpn }

class ClassroomUrlResolver {
  const ClassroomUrlResolver._();

  static const directHost = 'classroom.cc.shu.edu.cn';
  static const directBaseUrl = 'https://$directHost';
  static const webVpnHost =
      'https-classroom-cc-shu-edu-cn-443.webvpn.shu.edu.cn';
  static const webVpnBaseUrl = 'https://$webVpnHost';

  static bool _usesWebVpn = false;
  static int _revision = 0;

  static bool get usesWebVpn => _usesWebVpn;
  static int get revision => _revision;
  static ClassroomAccessMode get accessMode =>
      usesWebVpn ? ClassroomAccessMode.webVpn : ClassroomAccessMode.direct;

  static void configure({required bool useWebVpn}) {
    if (_usesWebVpn != useWebVpn) _revision++;
    _usesWebVpn = useWebVpn;
  }

  static String get baseUrl => baseUrlFor(accessMode);

  static String baseUrlFor(ClassroomAccessMode mode) =>
      mode == ClassroomAccessMode.webVpn ? webVpnBaseUrl : directBaseUrl;

  static Uri get baseUri => Uri.parse(baseUrl);

  static Uri uri(String path, {ClassroomAccessMode? accessMode}) {
    final baseUrl = baseUrlFor(accessMode ?? ClassroomUrlResolver.accessMode);
    final normalized = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$baseUrl$normalized');
  }
}

class ClassroomAccessWindow {
  const ClassroomAccessWindow._();

  static bool isExternalAccessOpen(DateTime instant) {
    final shanghaiTime = instant.toUtc().add(const Duration(hours: 8));
    return shanghaiTime.hour >= 7 && shanghaiTime.hour < 23;
  }

  static String directFailureMessage({
    String? detail,
    DateTime? now,
    bool webVpnEnabled = false,
  }) {
    final prefix =
        detail == null || detail.trim().isEmpty ? '' : '${detail.trim()}。';
    if (!isExternalAccessOpen(now ?? DateTime.now())) {
      final suggestion = webVpnEnabled
          ? '请连接校园网或学校 VPN 后重试。'
          : '请连接校园网、学校 VPN，或开启 WebVPN 后重试。';
      return '$prefix每日 23:00–次日 07:00 空教室仅支持校内访问。'
          '$suggestion';
    }
    final fallback = prefix.isEmpty ? '空教室暂时无法访问，请稍后重试。' : prefix;
    return '$fallback校外开放时段为每日 07:00–23:00。';
  }

  static String webVpnFailureMessage({
    String? detail,
    bool serviceUnavailable = false,
    DateTime? now,
  }) {
    final prefix =
        serviceUnavailable ? 'WebVPN 服务暂时不可用。' : '通过 WebVPN 访问空教室失败。';
    final reason = detail?.trim().replaceFirst(RegExp(r'[。.!！]+$'), '');
    final explanation = serviceUnavailable || reason == null || reason.isEmpty
        ? ''
        : '$reason。';
    if (isExternalAccessOpen(now ?? DateTime.now())) {
      return '$prefix$explanation当前为校外开放时段（每日 07:00–23:00），可尝试直连。';
    }
    return '$prefix$explanation每日 23:00–次日 07:00 仅支持校内访问，'
        '连接校园网或学校 VPN 后可尝试直连。';
  }
}
