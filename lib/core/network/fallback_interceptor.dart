import 'package:dio/dio.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/core/utils/logger.dart';
import 'package:echoes/core/platform/platform_file_bridge.dart';

class FallbackInterceptor extends Interceptor {
  static const _tag = 'FALLBACK';
  static const allowRetryExtraKey = 'echo.allowFallbackRetry';
  static const _requestRouteKey = 'echo.requestRoute';
  static const _retryRouteKey = 'echo.retryRoute';
  final AddressPool _addressPool;
  final Dio _dio;
  final void Function()? onRequestSuccess;

  (String, String, String)? _failureRoute;
  int _consecutiveFailures = 0;
  final _switches =
      <((String, String, String), (String, String, String)), Future<bool>>{};

  FallbackInterceptor(this._addressPool, this._dio, {this.onRequestSuccess});

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final absolute = options.path.startsWith(RegExp(r'https?://'));
    if (absolute) {
      options.extra[_requestRouteKey] = null;
      return handler.next(options);
    }
    final selected =
        _addressPool.readyAddress ?? await _addressPool.waitForReadyAddress();
    final active = _addressPool.readyAddress;
    if (active == null || selected?.libraryId != active.libraryId) {
      return handler.reject(
        DioException.connectionError(
          requestOptions: options,
          reason: 'No verified active server address available',
        ),
      );
    }
    final route = active.routeIdentity;
    final expectedRetryRoute = options.extra[_retryRouteKey];
    if (expectedRetryRoute != null && route != expectedRetryRoute) {
      handler.reject(
        DioException.requestCancelled(
          requestOptions: options,
          reason: 'Active music library or address changed before retry',
        ),
      );
      return;
    }
    options.baseUrl = active.url;
    options.extra[_requestRouteKey] = route;
    if (_failureRoute != route) {
      _failureRoute = route;
      _consecutiveFailures = 0;
    }
    Logger.debugWithTag(
      _tag,
      'request ${options.method} ${options.path} via '
      '${active.label}',
    );
    super.onRequest(options, handler);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (_isCurrentRoute(response.requestOptions)) {
      _consecutiveFailures = 0;
      onRequestSuccess?.call();
    }
    super.onResponse(response, handler);
  }

  bool _isCurrentRoute(RequestOptions options) {
    final route = options.extra[_requestRouteKey];
    return route != null &&
        route == _failureRoute &&
        route == _addressPool.activeAddress?.routeIdentity;
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    final canRetry =
        options.extra[allowRetryExtraKey] != false &&
        (!_addressPool.isManualMode || _addressPool.autoFallback);
    if (!_isCurrentRoute(options)) {
      final sent = options.extra[_requestRouteKey];
      final active = _addressPool.readyAddress;
      if (canRetry &&
          _isConnectionError(err) &&
          sent is (String, String, String) &&
          active != null &&
          sent.$1 == active.libraryId &&
          sent != active.routeIdentity) {
        await _retryOn(active, err, handler);
        return;
      }
      return handler.next(err);
    }
    if (!_isConnectionError(err)) {
      if (err.response != null) _consecutiveFailures = 0;
      return handler.next(err);
    }

    _consecutiveFailures++;
    Logger.warnWithTag(
      _tag,
      'connection error, consecutiveFailures=$_consecutiveFailures '
      'path=${options.path}',
      err,
    );
    if (_consecutiveFailures < 2) return handler.next(err);

    final current = _addressPool.activeAddress!;
    _addressPool.markFailed(current);
    if (!canRetry) return handler.next(err);

    final next = _addressPool.getNextAvailable();
    if (next == null || next.id == current.id) return handler.next(err);
    Logger.infoWithTag(
      _tag,
      'trying switch: ${current.label} -> ${next.label}',
    );
    final key = (current.routeIdentity, next.routeIdentity);
    final switched = await _switches.putIfAbsent(
      key,
      () => _addressPool.switchTo(next, manual: false).whenComplete(() {
        _switches.remove(key);
      }),
    );
    if (!switched ||
        _addressPool.activeAddress?.routeIdentity != next.routeIdentity) {
      return handler.next(err);
    }

    await _retryOn(next, err, handler);
  }

  Future<void> _retryOn(
    ServerAddress next,
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    options.extra[_retryRouteKey] = next.routeIdentity;
    options.extra[allowRetryExtraKey] = false;
    try {
      final response = await _dio.fetch(options);
      Logger.infoWithTag(
        _tag,
        'retry succeeded on ${next.label} path=${options.path}',
      );
      return handler.resolve(response);
    } on DioException catch (retryError) {
      return handler.next(retryError);
    } catch (error) {
      Logger.warnWithTag(_tag, 'retry failed on ${next.label}', error);
      return handler.next(err);
    }
  }

  bool _isConnectionError(DioException err) {
    return err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.receiveTimeout ||
        err.type == DioExceptionType.connectionError ||
        (err.type == DioExceptionType.unknown &&
            (isSocketException(err.error) ||
                err.message?.contains('SocketException') == true));
  }
}
