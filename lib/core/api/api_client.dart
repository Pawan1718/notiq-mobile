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
        final token = await _session.readValidToken();
        if (token == null) {
          onUnauthorized?.call();
          handler.reject(DioException(requestOptions:options,error:'Session expired'));
          return;
        }
        if (_closed || (_boundToken != null && _boundToken != token)) {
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
        if (await _session.clearIfToken(token)) onUnauthorized?.call();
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
  bool _closed = false;
  String? _boundToken;
  void close() { _closed = true; _boundToken = null; onUnauthorized = null; dio.close(force: true); }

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
