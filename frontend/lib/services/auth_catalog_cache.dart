import 'dart:convert';
import 'package:http/http.dart' as http;
import 'auth_service.dart';


// Keeps catalogue requests shared between Login and Register.
class AuthCatalogCache {
  static final Map<String, Future<List<Map<String, dynamic>>>> _pending = {};

  static Future<List<Map<String, dynamic>>> fetch(String path) {
    // share only in-flight requests.
    return _pending.putIfAbsent(path, () {
      return _fetchFromServer(path).whenComplete(() {
        _pending.remove(path);
      });
    });
  }

  static Future<List<Map<String, dynamic>>> _fetchFromServer(
    String path,
  ) async {
    try {
      final response = await http
          .get(Uri.parse('${AuthService.baseUrl}$path'))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) {
        throw Exception('Unable to load academic catalogue');
      }

      final decoded = jsonDecode(response.body) as List;

      return decoded
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    } catch (_) {
      // Failed requests must remain retryable.
      _pending.remove(path);
      rethrow;
    }
  }

  static void warmUp() {
    fetch('/catalog/universities').then<void>((_) {}, onError: (Object _) {});
  }
}
