import 'package:dio/dio.dart';
import '../auth/secure_session_store.dart';
import 'api_config.dart';
import 'api_response.dart';

class ApiClient {
  ApiClient(this._session)
      : dio = Dio(BaseOptions(
          baseUrl: ApiConfig.baseUrl,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
          headers: {'Accept': 'application/json'},
          validateStatus: (code) => code != null && code < 500,
          followRedirects: false,
        )) {
    dio.interceptors
        .add(InterceptorsWrapper(onRequest: (options, handler) async {
      if (_closed) { handler.reject(DioException(requestOptions:options,error:'Session client closed')); return; }
      final base = Uri.parse(ApiConfig.baseUrl);
      if (options.uri.origin != base.origin) {
        handler.reject(DioException(requestOptions:options,error:'Unexpected API origin'));
        return;
      }
      options.headers.removeWhere((key, _) => key.toLowerCase() == 'authorization');
      if (options.extra['noAuth'] != true) {
        String? token;
        try {
          token = await _session.readValidToken();
          if (token == null && !_closed) {
            if (await (onRefresh?.call() ?? Future<bool>.value(false))) {
              token = await _session.readValidToken();
            }
          }
        } catch (error) {
          handler.reject(DioException(
            requestOptions: options,
            error: error,
            type: DioExceptionType.unknown,
          ));
          return;
        }
        if (token == null) {
          handler.reject(DioException(requestOptions:options,error:'Authentication unavailable'));
          return;
        }
        if (_closed || (_boundToken != null && _boundToken != token && options.extra['authRetried'] != true)) {
          handler.reject(DioException(requestOptions:options,error:'Session changed')); return;
        }
        _boundToken = token;
        options.headers['Authorization'] = 'Bearer $token';
        options.extra['sessionToken'] = token;
      }
      handler.next(options);
    }, onResponse: (response, handler) async {
      final token = response.requestOptions.extra.remove('sessionToken');
      if (_closed) { handler.reject(DioException(requestOptions:response.requestOptions,error:'Session client closed')); return; }
      if (response.statusCode == 401 && token is String) {
        if (response.requestOptions.extra['authRetried'] != true) {
          bool refreshed = false;
          try {
            refreshed = await (onRefresh?.call() ?? Future<bool>.value(false));
          } catch (_) {}
          if (refreshed && !_closed) {
            final freshToken = await _session.readValidToken();
            if (freshToken != null && freshToken != token) {
              _boundToken = freshToken;
              final retry = response.requestOptions.copyWith(
                headers: {
                  ...response.requestOptions.headers,
                  'Authorization': 'Bearer $freshToken',
                },
                extra: {
                  ...response.requestOptions.extra,
                  'authRetried': true,
                  'sessionToken': freshToken,
                },
              );
              try {
                handler.resolve(await dio.fetch<Object?>(retry));
              } catch (error) {
                handler.reject(error is DioException
                    ? error : DioException(requestOptions:retry,error:error));
              }
              return;
            }
          }
        }
        // Only an explicit refresh denial should end the persisted session;
        // transient network failures must not log the user out.
      }
      if (response.statusCode != null && response.statusCode! >= 300 && response.statusCode! < 400) {
        handler.reject(DioException(requestOptions:response.requestOptions,error:'Unexpected API redirect'));
        return;
      }
      handler.next(response);
    }));
  }

  final SecureSessionStore _session;
  final Dio dio;
  void Function()? onUnauthorized;
  Future<bool> Function()? onRefresh;
  bool _closed = false;
  String? _boundToken;
  void close() { _closed = true; _boundToken = null; onUnauthorized = null; onRefresh = null; dio.close(force: true); }

  Future<ApiResponse<T>> mutate<T>(
      String path, String method, T Function(Object?) parse,
      {Map<String, dynamic>? payload}) async {
    try {
      final response = await dio.request<Object?>(
        path,
        data: payload,
        options: Options(method: method),
      );
      final body = response.data;
      if (body is! Map<String, dynamic>) {
        throw ApiFailure('Unexpected server response.',
            statusCode: response.statusCode);
      }
      final result = ApiResponse<T>.fromJson(body, parse);
      if ((response.statusCode ?? 500) >= 400 || !result.success) {
        throw ApiFailure(
            result.message.isNotEmpty ? result.message : 'Request failed.',
            statusCode: response.statusCode,
            serverRejected: body['success'] == false &&
                (response.statusCode ?? 500) < 300);
      }
      return result;
    } on DioException catch (_) {
      throw const ApiFailure('Unable to send request. Check your connection.');
    }
  }

  Future<ApiResponse<T>> get<T>(String path, T Function(Object?) parse, {CancelToken? cancelToken}) async {
    try {
      final response = await dio.get<Object?>(path, cancelToken: cancelToken);
      final body = response.data;
      if (body is! Map<String, dynamic>) {
        throw ApiFailure('Unexpected server response.',
            statusCode: response.statusCode);
      }
      final result = ApiResponse<T>.fromJson(body, parse);
      if ((response.statusCode ?? 500) >= 400 || !result.success) {
        throw ApiFailure(
            result.message.isNotEmpty ? result.message : 'Request failed.',
            statusCode: response.statusCode);
      }
      return result;
    } on DioException catch (_) {
      throw const ApiFailure('Unable to load data. Check your connection.');
    }
  }

  Future<ApiResponse<T>> post<T>(
      String path, Map<String, dynamic> payload, T Function(Object?) parse,
      {bool anonymous = false}) async {
    try {
      final response = await dio.post<Object?>(path,
          data: payload, options: Options(extra: {'noAuth': anonymous}));
      final body = response.data;
      if (body is! Map<String, dynamic>) {
        throw ApiFailure('Unexpected server response.',
            statusCode: response.statusCode);
      }
      final result = ApiResponse<T>.fromJson(body, parse);
      if ((response.statusCode ?? 500) >= 400 || !result.success) {
        throw ApiFailure(
            result.message.isNotEmpty ? result.message : 'Request failed.',
            statusCode: response.statusCode);
      }
      return result;
    } on DioException catch (error) {
      throw ApiFailure(error.type == DioExceptionType.connectionTimeout ||
              error.type == DioExceptionType.receiveTimeout
          ? 'Connection timed out. Please retry.'
          : 'Unable to connect. Check your connection.');
    }
  }
}
