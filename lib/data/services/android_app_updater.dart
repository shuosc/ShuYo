import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path_provider/path_provider.dart';

import '../models/client_backend.dart';

class ApkVerificationResult {
  const ApkVerificationResult({
    required this.ok,
    this.code = '',
    this.message = '',
  });

  final bool ok;
  final String code;
  final String message;
}

abstract class AndroidUpdatePlatformBridge {
  Future<List<String>> supportedAbis();
  Future<bool> canRequestPackageInstalls();
  Future<bool> requestInstallPermission();
  Future<ApkVerificationResult> verifyApk({
    required String filePath,
    required String expectedSha256,
  });
  Future<bool> installApk(String filePath);
  Future<int> cleanupCachedApks({String? keepFilename});
}

class MethodChannelAndroidUpdateBridge implements AndroidUpdatePlatformBridge {
  const MethodChannelAndroidUpdateBridge();

  static const _channel = MethodChannel('work.shuyo.app/app_updater');

  @override
  Future<List<String>> supportedAbis() async {
    if (!Platform.isAndroid) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('supportedAbis');
      return raw?.map((e) => e.toString()).toList(growable: false) ?? const [];
    } on Object {
      return const [];
    }
  }

  @override
  Future<bool> canRequestPackageInstalls() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('canRequestPackageInstalls') ??
          false;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> requestInstallPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('requestInstallPermission') ??
          false;
    } on Object {
      return false;
    }
  }

  @override
  Future<ApkVerificationResult> verifyApk({
    required String filePath,
    required String expectedSha256,
  }) async {
    if (!Platform.isAndroid) {
      return const ApkVerificationResult(
        ok: false,
        code: 'unsupported',
        message: '当前平台不支持应用内安装',
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('verifyApk', {
        'filePath': filePath,
        'expectedSha256': expectedSha256,
      });
      if (raw == null) {
        return const ApkVerificationResult(
          ok: false,
          code: 'empty_result',
          message: '安装包校验失败',
        );
      }
      return ApkVerificationResult(
        ok: raw['ok'] == true,
        code: raw['code']?.toString() ?? '',
        message: raw['message']?.toString() ?? '安装包校验失败',
      );
    } on Object {
      return const ApkVerificationResult(
        ok: false,
        code: 'verify_error',
        message: '安装包校验异常，请改用浏览器下载',
      );
    }
  }

  @override
  Future<bool> installApk(String filePath) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('installApk', {
            'filePath': filePath,
          }) ??
          false;
    } on Object {
      return false;
    }
  }

  @override
  Future<int> cleanupCachedApks({String? keepFilename}) async {
    if (!Platform.isAndroid) return 0;
    try {
      return await _channel.invokeMethod<int>('cleanupCachedApks', {
            'keepFilename': keepFilename,
          }) ??
          0;
    } on Object {
      return 0;
    }
  }
}

enum AndroidUpdateStage {
  idle,
  downloading,
  verifying,
  awaitingPermission,
  permissionDenied,
  readyToInstall,
  launchingInstaller,
  failed,
}

class AndroidUpdateState {
  const AndroidUpdateState({
    this.stage = AndroidUpdateStage.idle,
    this.release,
    this.policy,
    this.isForced = false,
    this.receivedBytes = 0,
    this.totalBytes,
    this.filePath,
    this.errorMessage,
    this.minimized = false,
  });

  final AndroidUpdateStage stage;
  final ClientReleaseInfo? release;
  final ClientUpdatePolicyInfo? policy;
  final bool isForced;
  final int receivedBytes;
  final int? totalBytes;
  final String? filePath;
  final String? errorMessage;
  final bool minimized;

  bool get isActive =>
      stage == AndroidUpdateStage.downloading ||
      stage == AndroidUpdateStage.verifying ||
      stage == AndroidUpdateStage.awaitingPermission ||
      stage == AndroidUpdateStage.readyToInstall ||
      stage == AndroidUpdateStage.launchingInstaller;

  double? get progress {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (receivedBytes / total).clamp(0.0, 1.0);
  }

  AndroidUpdateState copyWith({
    AndroidUpdateStage? stage,
    ClientReleaseInfo? release,
    ClientUpdatePolicyInfo? policy,
    bool? isForced,
    int? receivedBytes,
    int? totalBytes,
    bool clearTotalBytes = false,
    String? filePath,
    bool clearFilePath = false,
    String? errorMessage,
    bool clearError = false,
    bool? minimized,
  }) {
    return AndroidUpdateState(
      stage: stage ?? this.stage,
      release: release ?? this.release,
      policy: policy ?? this.policy,
      isForced: isForced ?? this.isForced,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: clearTotalBytes ? null : (totalBytes ?? this.totalBytes),
      filePath: clearFilePath ? null : (filePath ?? this.filePath),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      minimized: minimized ?? this.minimized,
    );
  }
}

class AndroidAppUpdater extends ChangeNotifier {
  AndroidAppUpdater({
    AndroidUpdatePlatformBridge? bridge,
    http.Client Function()? clientFactory,
    Future<Directory> Function()? cacheDirLoader,
  })  : _bridge = bridge ?? const MethodChannelAndroidUpdateBridge(),
        _clientFactory = clientFactory ?? (() => IOClient(HttpClient())),
        _cacheDirLoader = cacheDirLoader ?? getApplicationCacheDirectory;

  static const defaultAllowedHosts = <String>{
    'download.shuyo.work',
    'github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
  };

  final AndroidUpdatePlatformBridge _bridge;
  final http.Client Function() _clientFactory;
  final Future<Directory> Function() _cacheDirLoader;

  AndroidUpdateState _state = const AndroidUpdateState();
  AndroidUpdateState get state => _state;

  http.Client? _activeClient;
  int _generation = 0;

  static bool isTrustedDownloadUrl(
    String rawUrl, {
    Iterable<String> extraAllowedHosts = const [],
  }) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return false;
    }
    final allowed = <String>{
      ...defaultAllowedHosts,
      for (final host in extraAllowedHosts) host.trim().toLowerCase(),
    };
    final host = uri.host.toLowerCase();
    return allowed.contains(host);
  }

  Future<AndroidApkArtifact?> resolveInstallableArtifact(
    ClientReleaseInfo release, {
    required List<String> allowedDownloadHosts,
  }) async {
    final abis = await _bridge.supportedAbis();
    if (abis.isEmpty) return null;
    final artifact = release.android.artifactForAbis(abis);
    if (artifact == null || !artifact.hasValidSha256) return null;
    if (!isTrustedDownloadUrl(
      artifact.url,
      extraAllowedHosts: allowedDownloadHosts,
    )) {
      return null;
    }
    return artifact;
  }

  Future<void> cleanupCachedApks() async {
    try {
      await _bridge.cleanupCachedApks();
    } on Object {
      // Cleanup is best effort.
    }
  }

  void minimizeToBackground() {
    if (_state.isForced) return;
    _setState(_state.copyWith(minimized: true));
  }

  void restoreFromBackground() {
    if (!_state.minimized) return;
    _setState(_state.copyWith(minimized: false));
  }

  void reset() {
    _generation++;
    _activeClient?.close();
    _activeClient = null;
    _setState(const AndroidUpdateState());
  }

  Future<void> cancel() async {
    final build = _state.release?.android.build;
    _generation++;
    _activeClient?.close();
    _activeClient = null;
    if (build != null) {
      await _deletePartFile(build);
    }
    _setState(const AndroidUpdateState());
  }

  Future<void> startUpdate({
    required ClientReleaseInfo release,
    required ClientUpdatePolicyInfo policy,
    required bool isForced,
  }) async {
    final gen = ++_generation;
    _activeClient?.close();
    _activeClient = null;

    final artifact = await resolveInstallableArtifact(
      release,
      allowedDownloadHosts: policy.allowedDownloadHosts,
    );
    if (gen != _generation) return;
    if (artifact == null) {
      _setState(
        AndroidUpdateState(
          stage: AndroidUpdateStage.failed,
          release: release,
          policy: policy,
          isForced: isForced,
          errorMessage: '当前版本未配置可校验的应用内安装包，请改用浏览器下载',
        ),
      );
      return;
    }

    final updatesDir = await _ensureUpdatesDir();
    final apkFile = File('${updatesDir.path}/shuyo-b${release.android.build}.apk');
    final partFile = File('${apkFile.path}.part');

    // Reuse an already-downloaded verified APK if present.
    if (await apkFile.exists()) {
      _setState(
        AndroidUpdateState(
          stage: AndroidUpdateStage.verifying,
          release: release,
          policy: policy,
          isForced: isForced,
          totalBytes: artifact.sizeBytes,
          receivedBytes: artifact.sizeBytes ?? 0,
          filePath: apkFile.path,
        ),
      );
      final cachedCheck = await _bridge.verifyApk(
        filePath: apkFile.path,
        expectedSha256: artifact.sha256,
      );
      if (gen != _generation) return;
      if (cachedCheck.ok) {
        await _proceedToInstall(
          gen: gen,
          apkPath: apkFile.path,
          release: release,
          policy: policy,
          isForced: isForced,
        );
        return;
      }
      await _safeDelete(apkFile);
    }

    _setState(
      AndroidUpdateState(
        stage: AndroidUpdateStage.downloading,
        release: release,
        policy: policy,
        isForced: isForced,
        receivedBytes: 0,
        totalBytes: artifact.sizeBytes,
      ),
    );

    final client = _clientFactory();
    _activeClient = client;
    IOSink? sink;
    try {
      final response = await _sendFollowingHttpsRedirects(
        client,
        Uri.parse(artifact.url),
      );
      if (gen != _generation) {
        client.close();
        return;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const HttpException('下载失败，请稍后重试');
      }
      final total = response.contentLength != null && response.contentLength! > 0
          ? response.contentLength
          : artifact.sizeBytes;
      if (await partFile.exists()) await _safeDelete(partFile);
      sink = partFile.openWrite();

      var received = 0;
      var lastEmit = DateTime.now();
      await for (final chunk in response.stream) {
        if (gen != _generation) {
          await sink.close();
          await _safeDelete(partFile);
          return;
        }
        sink.add(chunk);
        received += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastEmit) >= const Duration(milliseconds: 120) ||
            (total != null && received >= total)) {
          lastEmit = now;
          _setState(
            _state.copyWith(
              stage: AndroidUpdateStage.downloading,
              receivedBytes: received,
              totalBytes: total,
            ),
          );
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (gen != _generation) {
        await _safeDelete(partFile);
        return;
      }

      if (await apkFile.exists()) await _safeDelete(apkFile);
      await partFile.rename(apkFile.path);
      _activeClient = null;
      client.close();

      _setState(
        _state.copyWith(
          stage: AndroidUpdateStage.verifying,
          receivedBytes: received,
          totalBytes: total ?? received,
          filePath: apkFile.path,
        ),
      );

      final verified = await _bridge.verifyApk(
        filePath: apkFile.path,
        expectedSha256: artifact.sha256,
      );
      if (gen != _generation) return;
      if (!verified.ok) {
        await _safeDelete(apkFile);
        _setState(
          _state.copyWith(
            stage: AndroidUpdateStage.failed,
            clearFilePath: true,
            errorMessage: verified.message.isNotEmpty
                ? verified.message
                : '安装包校验失败，请改用浏览器下载',
          ),
        );
        return;
      }

      await _bridge.cleanupCachedApks(keepFilename: 'shuyo-b${release.android.build}.apk');
      if (gen != _generation) return;

      if (_state.minimized) {
        _setState(
          _state.copyWith(
            stage: AndroidUpdateStage.readyToInstall,
            filePath: apkFile.path,
          ),
        );
        return;
      }

      await _proceedToInstall(
        gen: gen,
        apkPath: apkFile.path,
        release: release,
        policy: policy,
        isForced: isForced,
      );
    } on Object {
      if (sink != null) {
        try {
          await sink.close();
        } on Object {
          // Ignore close errors.
        }
      }
      await _safeDelete(partFile);
      client.close();
      if (_activeClient == client) _activeClient = null;
      if (gen != _generation) return;
      _setState(
        _state.copyWith(
          stage: AndroidUpdateStage.failed,
          errorMessage: '下载失败，请检查网络后重试或改用浏览器下载',
        ),
      );
    }
  }

  Future<void> triggerInstallFromReady() async {
    final path = _state.filePath;
    final release = _state.release;
    final policy = _state.policy;
    if (path == null || release == null || policy == null) return;
    await _proceedToInstall(
      gen: _generation,
      apkPath: path,
      release: release,
      policy: policy,
      isForced: _state.isForced,
    );
  }

  Future<void> requestPermissionAndInstall() async {
    final path = _state.filePath;
    if (path == null) return;
    final gen = _generation;
    _setState(_state.copyWith(stage: AndroidUpdateStage.awaitingPermission));
    final granted = await _bridge.requestInstallPermission();
    if (gen != _generation) return;
    if (!granted) {
      _setState(
        _state.copyWith(
          stage: AndroidUpdateStage.permissionDenied,
          errorMessage: '未获得安装更新包权限，开启后返回即可继续安装',
        ),
      );
      return;
    }
    await _launchInstaller(gen, path);
  }

  Future<void> _proceedToInstall({
    required int gen,
    required String apkPath,
    required ClientReleaseInfo release,
    required ClientUpdatePolicyInfo policy,
    required bool isForced,
  }) async {
    final canInstall = await _bridge.canRequestPackageInstalls();
    if (gen != _generation) return;
    if (!canInstall) {
      _setState(
        _state.copyWith(
          stage: AndroidUpdateStage.permissionDenied,
          filePath: apkPath,
          errorMessage: '需要允许 ShuYo 安装更新包，开启后返回即可继续安装',
        ),
      );
      return;
    }
    await _launchInstaller(gen, apkPath);
  }

  Future<void> _launchInstaller(int gen, String apkPath) async {
    _setState(
      _state.copyWith(
        stage: AndroidUpdateStage.launchingInstaller,
        filePath: apkPath,
        clearError: true,
      ),
    );
    final launched = await _bridge.installApk(apkPath);
    if (gen != _generation) return;
    if (!launched) {
      _setState(
        _state.copyWith(
          stage: AndroidUpdateStage.failed,
          errorMessage: '无法打开系统安装程序，请改用浏览器下载安装',
        ),
      );
      return;
    }
    _setState(
      _state.copyWith(
        stage: AndroidUpdateStage.readyToInstall,
        filePath: apkPath,
      ),
    );
  }

  Future<http.StreamedResponse> _sendFollowingHttpsRedirects(
    http.Client client,
    Uri initialUri,
  ) async {
    var current = initialUri;
    for (var hops = 0; hops < 6; hops++) {
      if (current.scheme != 'https') {
        throw const HttpException('下载地址必须使用 HTTPS');
      }
      final request = http.Request('GET', current)..followRedirects = false;
      final response = await client.send(request);
      final status = response.statusCode;
      if (status == 301 || status == 302 || status == 303 || status == 307 || status == 308) {
        final location = response.headers['location'];
        await response.stream.drain<void>();
        if (location == null || location.trim().isEmpty) {
          throw const HttpException('下载跳转地址无效');
        }
        current = current.resolve(location.trim());
        continue;
      }
      return response;
    }
    throw const HttpException('下载跳转次数过多');
  }

  Future<Directory> _ensureUpdatesDir() async {
    final root = await _cacheDirLoader();
    final dir = Directory('${root.path}/updates');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _deletePartFile(int build) async {
    try {
      final root = await _cacheDirLoader();
      await _safeDelete(File('${root.path}/updates/shuyo-b$build.apk.part'));
    } on Object {
      // Ignore cleanup failures.
    }
  }

  Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on Object {
      // Ignore cleanup failures.
    }
  }

  void _setState(AndroidUpdateState next) {
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _generation++;
    _activeClient?.close();
    _activeClient = null;
    super.dispose();
  }
}

String formatByteSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
