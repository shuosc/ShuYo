import 'package:flutter_test/flutter_test.dart';
import 'package:shuyo/core/campus_service_route.dart';

void main() {
  group('CampusServiceRoute', () {
    test('maps direct and WebVPN hosts for supported services', () {
      final academic = CampusServiceRoutes.of(CampusService.academic);
      expect(academic.supportsWebVpn, isTrue);
      expect(academic.hostFor(CampusTransport.direct), 'jwxt.shu.edu.cn');
      expect(
        academic.hostFor(CampusTransport.webVpn),
        'https-jwxt-shu-edu-cn-443.webvpn.shu.edu.cn',
      );

      final mapped = academic.mapUri(
        Uri.parse('https://jwxt.shu.edu.cn/sso/shulogin?code=abc&state=1'),
        transport: CampusTransport.webVpn,
      );
      expect(mapped.scheme, 'https');
      expect(mapped.host, 'https-jwxt-shu-edu-cn-443.webvpn.shu.edu.cn');
      expect(mapped.path, '/sso/shulogin');
      expect(mapped.queryParameters, {'code': 'abc', 'state': '1'});
    });

    test('normalizes legacy HTTP WebVPN hosts onto canonical HTTPS proxy', () {
      final academic = CampusServiceRoutes.academic;
      final normalized = academic.mapUri(
        Uri.parse(
          'http://http-jwxt-shu-edu-cn-80.webvpn.shu.edu.cn/jwglxt/ticketlogin?uid=1',
        ),
        transport: CampusTransport.webVpn,
      );
      expect(normalized.scheme, 'https');
      expect(normalized.host, 'https-jwxt-shu-edu-cn-443.webvpn.shu.edu.cn');
      expect(normalized.path, '/jwglxt/ticketlogin');
      expect(normalized.queryParameters, {'uid': '1'});
    });

    test('collapses leading slashes on OTP callback when requested', () {
      final mapped = CampusServiceRoutes.otp.mapUri(
        Uri.parse('https://otp.shu.edu.cn//Callback.aspx?code=xyz'),
        transport: CampusTransport.webVpn,
        collapseLeadingSlashes: true,
      );
      expect(mapped.host, 'https-otp-shu-edu-cn-443.webvpn.shu.edu.cn');
      expect(mapped.path, '/Callback.aspx');
      expect(mapped.queryParameters, {'code': 'xyz'});
    });

    test('never rewrites foreign hosts', () {
      final sso = Uri.parse('https://newsso.shu.edu.cn/oauth/authorize?a=1');
      expect(
        CampusServiceRoutes.academic.mapUri(
          sso,
          transport: CampusTransport.webVpn,
        ),
        sso,
      );
      final external = Uri.parse('https://example.com/path');
      expect(
        CampusServiceRoutes.classroom.mapUri(
          external,
          transport: CampusTransport.webVpn,
        ),
        external,
      );
    });

    test('direct-only services always resolve to direct transport', () {
      for (final service in [
        CampusService.graduate,
        CampusService.campusCard,
      ]) {
        final route = CampusServiceRoutes.of(service);
        expect(route.supportsWebVpn, isFalse);
        expect(
          route.effectiveTransport(CampusTransport.webVpn),
          CampusTransport.direct,
        );
        expect(
          route.hostFor(CampusTransport.webVpn),
          route.directHost,
        );
      }
    });
  });
}
