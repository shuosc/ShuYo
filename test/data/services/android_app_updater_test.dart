import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shuyo/data/models/client_backend.dart';
import 'package:shuyo/data/services/android_app_updater.dart';

class _FakeBridge implements AndroidUpdatePlatformBridge {
  List<String> abis = const ['arm64-v8a'];
  bool canInstall = true;
  bool requestGrantResult = true;
  ApkVerificationResult verificationResult =
      const ApkVerificationResult(ok: true);
  bool installResult = true;
  final List<String> installedPaths = [];
  int cleanupCalls = 0;

  @override
  Future<List<String>> supportedAbis() async => abis;

  @override
  Future<bool> canRequestPackageInstalls() async => canInstall;

  @override
  Future<bool> requestInstallPermission() async {
    canInstall = requestGrantResult;
    return requestGrantResult;
  }

  @override
  Future<ApkVerificationResult> verifyApk({
    required String filePath,
    required String expectedSha256,
  }) async =>
      verificationResult;

  @override
  Future<bool> installApk(String filePath) async {
    installedPaths.add(filePath);
    return installResult;
  }

  @override
  Future<int> cleanupCachedApks({String? keepFilename}) async {
    cleanupCalls++;
    return 0;
  }
}

ClientReleaseInfo _androidRelease({
  String url = 'https://download.shuyo.work/ShuYo-v1.1.0.apk',
  String sha256 =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
}) {
  return ClientReleaseInfo(
    id: 'rel_28',
    version: '1.1.0',
    build: 28,
    title: 'ShuYo 1.1.0',
    changelog: '- 优化',
    plainSummary: '优化',
    publishedAt: DateTime.utc(2026, 12, 13),
    createdAt: DateTime.utc(2026, 12, 13),
    updatedAt: DateTime.utc(2026, 12, 13),
    android: ClientReleaseAndroid(
      status: 'published',
      build: 28,
      publishedAt: DateTime.utc(2026, 12, 13),
      artifacts: {
        'arm64-v8a': AndroidApkArtifact(
          abi: 'arm64-v8a',
          url: url,
          sha256: sha256,
          sizeBytes: 12,
        ),
      },
      fallbackUrl: 'https://github.com/shuosc/ShuYo/releases/tag/v1.1.0',
    ),
    ios: const ClientReleaseIos(
      status: 'draft',
      version: '1.1.0',
      build: 28,
      publishedAt: null,
      promptMode: 'auto_when_store_ready',
      noDownloadLink: false,
      appStoreUrl: '',
    ),
  );
}

void main() {
  test('validates trusted HTTPS download hosts strictly', () {
    expect(
      AndroidAppUpdater.isTrustedDownloadUrl(
        'https://download.shuyo.work/ShuYo-v1.1.0.apk',
      ),
      isTrue,
    );
    expect(
      AndroidAppUpdater.isTrustedDownloadUrl(
        'http://download.shuyo.work/ShuYo-v1.1.0.apk',
      ),
      isFalse,
    );
    expect(
      AndroidAppUpdater.isTrustedDownloadUrl(
        'https://evil.example/ShuYo.apk',
      ),
      isFalse,
    );
  });

  test('rejects in-app update when SHA-256 is missing or ABI mismatches',
      () async {
    final bridge = _FakeBridge();
    final updater = AndroidAppUpdater(bridge: bridge);
    addTearDown(updater.dispose);

    expect(
      await updater.resolveInstallableArtifact(
        _androidRelease(sha256: ''),
        allowedDownloadHosts: const ['download.shuyo.work'],
      ),
      isNull,
    );

    bridge.abis = const ['x86_64'];
    expect(
      await updater.resolveInstallableArtifact(
        _androidRelease(),
        allowedDownloadHosts: const ['download.shuyo.work'],
      ),
      isNull,
    );
  });

  test('downloads APK, verifies SHA-256 & signature, and invokes installer',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('shuyo-updater-');
    addTearDown(() => tempDir.delete(recursive: true));

    final bridge = _FakeBridge();
    final updater = AndroidAppUpdater(
      bridge: bridge,
      cacheDirLoader: () async => tempDir,
      clientFactory: () => MockClient.streaming((request, bodyStream) async {
        final bytes = List<int>.filled(12, 65);
        return http.StreamedResponse(
          Stream<List<int>>.value(bytes),
          200,
          contentLength: bytes.length,
        );
      }),
    );
    addTearDown(updater.dispose);

    final release = _androidRelease();
    final policy = ClientUpdatePolicyInfo(
      platform: 'android',
      promptEnabled: true,
      minSupportedBuild: 0,
      snoozeDays: 3,
      allowedDownloadHosts: const ['download.shuyo.work'],
      latest: release,
    );

    await updater.startUpdate(
      release: release,
      policy: policy,
      isForced: false,
    );

    expect(updater.state.stage, AndroidUpdateStage.readyToInstall);
    expect(bridge.installedPaths.length, 1);
    expect(File(bridge.installedPaths.single).existsSync(), isTrue);
  });

  test('deletes tampered APK when verification fails', () async {
    final tempDir = await Directory.systemTemp.createTemp('shuyo-updater-bad-');
    addTearDown(() => tempDir.delete(recursive: true));

    final bridge = _FakeBridge()
      ..verificationResult = const ApkVerificationResult(
        ok: false,
        code: 'sha256_mismatch',
        message: '安装包校验未通过',
      );
    final updater = AndroidAppUpdater(
      bridge: bridge,
      cacheDirLoader: () async => tempDir,
      clientFactory: () => MockClient.streaming((request, bodyStream) async {
        final bytes = List<int>.filled(12, 66);
        return http.StreamedResponse(
          Stream<List<int>>.value(bytes),
          200,
          contentLength: bytes.length,
        );
      }),
    );
    addTearDown(updater.dispose);

    final release = _androidRelease();
    final policy = ClientUpdatePolicyInfo(
      platform: 'android',
      promptEnabled: true,
      minSupportedBuild: 0,
      snoozeDays: 3,
      allowedDownloadHosts: const ['download.shuyo.work'],
      latest: release,
    );

    await updater.startUpdate(
      release: release,
      policy: policy,
      isForced: false,
    );

    expect(updater.state.stage, AndroidUpdateStage.failed);
    expect(updater.state.errorMessage, contains('校验未通过'));
    expect(bridge.installedPaths, isEmpty);
    expect(
      File('${tempDir.path}/updates/shuyo-b28.apk').existsSync(),
      isFalse,
    );
  });

  test('prompts for unknown-sources permission and installs once granted',
      () async {
    final tempDir =
        await Directory.systemTemp.createTemp('shuyo-updater-perm-');
    addTearDown(() => tempDir.delete(recursive: true));

    final bridge = _FakeBridge()
      ..canInstall = false
      ..requestGrantResult = true;
    final updater = AndroidAppUpdater(
      bridge: bridge,
      cacheDirLoader: () async => tempDir,
      clientFactory: () => MockClient.streaming((request, bodyStream) async {
        final bytes = List<int>.filled(12, 67);
        return http.StreamedResponse(
          Stream<List<int>>.value(bytes),
          200,
          contentLength: bytes.length,
        );
      }),
    );
    addTearDown(updater.dispose);

    final release = _androidRelease();
    final policy = ClientUpdatePolicyInfo(
      platform: 'android',
      promptEnabled: true,
      minSupportedBuild: 0,
      snoozeDays: 3,
      allowedDownloadHosts: const ['download.shuyo.work'],
      latest: release,
    );

    await updater.startUpdate(
      release: release,
      policy: policy,
      isForced: false,
    );
    expect(updater.state.stage, AndroidUpdateStage.permissionDenied);
    expect(bridge.installedPaths, isEmpty);

    await updater.requestPermissionAndInstall();
    expect(bridge.installedPaths.length, 1);
    expect(updater.state.stage, AndroidUpdateStage.readyToInstall);
  });
}
