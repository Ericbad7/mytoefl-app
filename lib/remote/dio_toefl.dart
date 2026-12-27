import 'package:dio/dio.dart';
import 'package:toefl/remote/dio_http_interceptor.dart';
import 'package:toefl/remote/env.dart';
import 'package:toefl/remote/mock_dio_interceptor.dart';

class DioToefl {
  DioToefl._();

  static final instance = Dio(
    BaseOptions(
      responseType: ResponseType.plain,
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 20),
    ),
  )..interceptors.addAll([
      if (Env.useMockApi) MockDioInterceptor(),
      DioHttpInterceptor(),
    ]);
}
