
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'auth_service.dart';

class NotificationTemplateService {
  static Future<Map<String, dynamic>> get(String path) async {
    final token = await AuthService.getToken();
    if (token == null || token.isEmpty) {
      throw StateError('Please login again.');
    }
    final response = await http
        .get(
          Uri.parse('${AuthService.baseUrl}/notification-templates/$path'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 20));
    if (token != await AuthService.getToken()) {
      throw StateError('Notification account changed.');
    }
    if (response.statusCode != 200) {
      throw StateError('Notification template HTTP ${response.statusCode}');
    }
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  static String plain(dynamic value) => (value?.toString() ?? '')
      .replaceAll(RegExp(r'<\s*br\s*/?\s*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .trim();
}
