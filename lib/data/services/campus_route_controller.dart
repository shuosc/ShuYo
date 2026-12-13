import 'package:flutter/foundation.dart';

import '../../core/campus_service_route.dart';
import '../models/client_backend.dart';
import 'webvpn_gateway_service.dart';

/// Direct-first campus transport scheduler with per-service short-TTL
/// reachability memory and on-demand WebVPN fallback.
///
/// Design invariants:
/// - When [webVpnFallbackEnabled] is false (default, including first login),
///   every service runs strictly on [CampusTransport.direct].
/// - When [webVpnFallbackEnabled] is true, requests still prefer
///   [CampusTransport.direct] first so on-campus users and externally reachable
///   services never suffer from WebVPN instability.
/// - Once a direct request to a service fails due to transport unreachability,
///   subsequent requests to that service skip the direct wait for
///   [directUnreachableTtl] and go straight to WebVPN.
/// - Returning to the foreground or requesting a direct retry clears the cache
///   so direct connectivity is restored immediately without mutating the user's
///   global WebVPN preference.
class CampusRouteController {
  CampusRouteController({
    DateTime Function()? clock,
    this.directUnreachableTtl = const Duration(minutes: 4),
    WebVpnGatewayService? gateway,
  })  : _clock = clock ?? DateTime.now,
        _gateway = gateway ?? WebVpnGatewayService.shared;

  static final CampusRouteController shared = CampusRouteController();

  final DateTime Function() _clock;
  final Duration directUnreachableTtl;
  final WebVpnGatewayService _gateway;

  bool _webVpnFallbackEnabled = false;
  int _revision = 0;
  final Map<CampusService, DateTime> _directUnreachableAt = {};
  final Set<CampusService> _directPreferredServices = {};

  bool get webVpnFallbackEnabled => _webVpnFallbackEnabled;
  int get revision => _revision;
  WebVpnServiceStatus get webVpnServiceStatus => _gateway.serviceStatus;

  void configure({required bool webVpnFallbackEnabled}) {
    if (_webVpnFallbackEnabled != webVpnFallbackEnabled) {
      _webVpnFallbackEnabled = webVpnFallbackEnabled;
      _revision++;
      _directPreferredServices.clear();
      if (!webVpnFallbackEnabled) {
        _directUnreachableAt.clear();
      }
    }
  }

  void updateWebVpnServiceStatus(WebVpnServiceStatus status) {
    _gateway.updateServiceStatus(status);
  }

  bool isWebVpnServiceUnavailable({DateTime? now}) =>
      _gateway.isServiceUnavailable(now: now ?? _clock());

  bool isDirectRecentlyUnreachable(CampusService service, {DateTime? now}) {
    final recorded = _directUnreachableAt[service];
    if (recorded == null) return false;
    final current = now ?? _clock();
    if (current.isBefore(recorded) ||
        current.difference(recorded) >= directUnreachableTtl) {
      _directUnreachableAt.remove(service);
      return false;
    }
    return true;
  }

  void markDirectUnreachable(CampusService service, {DateTime? now}) {
    _directUnreachableAt[service] = now ?? _clock();
  }

  void markDirectReachable(CampusService service) {
    _directUnreachableAt.remove(service);
  }

  bool isDirectPreferred(CampusService service) =>
      _directPreferredServices.contains(service);

  /// Pins [service] to [CampusTransport.direct] without disabling WebVPN for
  /// other services, clearing any cached direct-failure mark for [service].
  void preferDirect(CampusService service) {
    _directUnreachableAt.remove(service);
    _directPreferredServices.add(service);
    _revision++;
  }

  /// Releases a per-service direct override so [service] can fall back to
  /// WebVPN again when direct access is unavailable.
  void clearDirectPreference(CampusService service) {
    if (_directPreferredServices.remove(service)) {
      _revision++;
    }
  }

  /// Resets cached direct-failure marks and transient per-service direct pins
  /// (e.g., on app resume or network transitions) so connectivity changes and
  /// closed-window transitions are picked up promptly.
  void resetReachabilityCache() {
    _directUnreachableAt.clear();
    if (_directPreferredServices.isNotEmpty) {
      _directPreferredServices.clear();
      _revision++;
    }
  }

  /// Chooses the starting transport for [service].
  CampusTransport preferredTransport(CampusService service, {DateTime? now}) {
    final route = CampusServiceRoutes.of(service);
    if (!route.supportsWebVpn ||
        !_webVpnFallbackEnabled ||
        _directPreferredServices.contains(service)) {
      return CampusTransport.direct;
    }
    if (isWebVpnServiceUnavailable(now: now)) {
      return CampusTransport.direct;
    }
    if (isDirectRecentlyUnreachable(service, now: now)) {
      return CampusTransport.webVpn;
    }
    return CampusTransport.direct;
  }

  /// Executes an idempotent read [operation] with direct-first routing and
  /// automatic WebVPN / direct fallback.
  ///
  /// Non-idempotent write operations must NOT use this helper; they should
  /// reuse the already-verified transport from the preceding read phase.
  Future<T> runRead<T>({
    required CampusService service,
    required Future<T> Function(CampusTransport transport) operation,
    required bool Function(Object error) isTransportFailure,
    bool Function(Object error)? isWebVpnAuthError,
    Future<bool> Function()? recoverWebVpnSession,
    CampusTransport? forcedTransport,
  }) async {
    final route = CampusServiceRoutes.of(service);
    final initial = forcedTransport != null
        ? route.effectiveTransport(forcedTransport)
        : preferredTransport(service);

    if (initial == CampusTransport.direct) {
      try {
        final result = await operation(CampusTransport.direct);
        markDirectReachable(service);
        return result;
      } on Object catch (error) {
        final canFallbackToWebVpn = forcedTransport == null &&
            !_directPreferredServices.contains(service) &&
            route.supportsWebVpn &&
            _webVpnFallbackEnabled &&
            !isWebVpnServiceUnavailable() &&
            isTransportFailure(error);
        if (!canFallbackToWebVpn) rethrow;
        markDirectUnreachable(service);
        return _runOverWebVpn(
          service: service,
          operation: operation,
          isWebVpnAuthError: isWebVpnAuthError,
          recoverWebVpnSession: recoverWebVpnSession,
        );
      }
    }

    // Starting on WebVPN because direct recently failed for this service.
    try {
      return await _runOverWebVpn(
        service: service,
        operation: operation,
        isWebVpnAuthError: isWebVpnAuthError,
        recoverWebVpnSession: recoverWebVpnSession,
      );
    } on Object catch (error) {
      final canTryDirect = forcedTransport == null &&
          (isTransportFailure(error) ||
              (isWebVpnAuthError?.call(error) == true &&
                  isWebVpnServiceUnavailable()));
      if (!canTryDirect) rethrow;
      // WebVPN failed — clear the stale direct-failure memory and probe direct
      // once in case the user returned to campus Wi-Fi or school VPN.
      markDirectReachable(service);
      try {
        return await operation(CampusTransport.direct);
      } on Object {
        markDirectUnreachable(service);
        Error.throwWithStackTrace(error, StackTrace.current);
      }
    }
  }

  Future<T> _runOverWebVpn<T>({
    required CampusService service,
    required Future<T> Function(CampusTransport transport) operation,
    bool Function(Object error)? isWebVpnAuthError,
    Future<bool> Function()? recoverWebVpnSession,
  }) async {
    try {
      return await operation(CampusTransport.webVpn);
    } on Object catch (error) {
      if (isWebVpnAuthError?.call(error) == true &&
          recoverWebVpnSession != null &&
          !isWebVpnServiceUnavailable()) {
        final recovered = await recoverWebVpnSession();
        if (recovered) {
          return operation(CampusTransport.webVpn);
        }
      }
      rethrow;
    }
  }

  @visibleForTesting
  void resetForTesting() {
    _webVpnFallbackEnabled = false;
    _revision = 0;
    _directUnreachableAt.clear();
    _directPreferredServices.clear();
    _gateway.updateServiceStatus(const WebVpnServiceStatus.unknown());
  }
}
