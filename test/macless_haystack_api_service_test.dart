import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myhaystack/core/services/macless_haystack_api_service.dart';

void main() {
  test(
    'uses legacy auth for version discovery and older live lookups',
    () async {
      const url = 'https://history.example/lookup';
      const lookupId = 'hashed-lookup-id';
      final dio = Dio();
      var banner = ' Macless Haystack 2026.4\n';
      var checkingConnection = false;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            expect(request.uri.toString(), url);
            expect(
              request.headers['Authorization'],
              checkingConnection ? isNull : 'Basic dXNlcjpwYXNz',
            );
            if (request.method == 'GET') {
              expect(request.responseType, ResponseType.plain);
            } else {
              expect(request.method, 'POST');
              expect(request.data, {
                'ids': checkingConnection ? [] : [lookupId],
                'days': 1,
              });
            }
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: request.method == 'GET' ? banner : {'results': []},
              ),
            );
          },
        ),
      );
      final legacy = MaclessHaystackApiService(dio: dio);
      Future<String?> version() => legacy.getBackendVersion(
        serverUrl: url,
        username: 'user',
        password: 'pass',
      );
      expect(await version(), 'Macless Haystack 2026.4');
      banner = 'Nothing to see here';
      expect(await version(), isNull);
      expect(
        await legacy.fetchLocationReports(
          serverUrl: url,
          username: 'user',
          password: 'pass',
          hashedAdvertisementKeys: [lookupId],
          daysToFetch: 1,
        ),
        isEmpty,
      );
      checkingConnection = true;
      expect(await legacy.checkConnection(serverUrl: url), isTrue);
    },
  );
}
