import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

typedef RowData = Map<String, dynamic>;
int numOf(dynamic n) => int.parse(n.toString());
String money(int cents) => 'S/ ${(cents / 100).toStringAsFixed(2)}';
List<RowData> rows(dynamic list) => (list as List).cast<RowData>();
String keyForRequest() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class Failure implements Exception {
  final String message;
  final int code;
  Failure(this.message, [this.code = 0]);
  @override
  String toString() => message;
}

class Api {
  static String get defaultUrl {
    const configured = String.fromEnvironment('API_URL');
    if (configured.isNotEmpty) return configured;
    if (kDebugMode &&
        kIsWeb &&
        ['localhost', '127.0.0.1'].contains(Uri.base.host) &&
        Uri.base.hasPort &&
        Uri.base.port != 80 &&
        Uri.base.port != 443) {
      return 'http://localhost/brasa_api/index.php';
    }
    if (kIsWeb) return Uri.base.resolve('/brasa_api/index.php').toString();
    if (defaultTargetPlatform == TargetPlatform.android) return 'http://192.168.1.38/brasa_api/index.php';
    return 'http://192.168.1.38/brasa_api/index.php';
  }

  String url = defaultUrl, token = '';
  Future<RowData> call(String action, [RowData? body]) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      throw Failure('Revisa la dirección de la API.');
    }
    final endpoint = uri.replace(queryParameters: {'action': action});
    final headers = {
      'Content-Type': 'application/json',
      if (token.isNotEmpty) 'X-Brasa-Token': token,
    };
    try {
      final response = await (body == null
              ? http.get(endpoint, headers: headers)
              : http.post(endpoint, headers: headers, body: jsonEncode(body)))
          .timeout(const Duration(seconds: 12));
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (json is! RowData) throw const FormatException();
      if (response.statusCode != 200) {
        throw Failure(
          json['error'] ?? 'Error del servidor.',
          response.statusCode,
        );
      }
      return json;
    } on TimeoutException {
      throw Failure(
        'La API tardó demasiado. Comprueba la conexión y reintenta.',
      );
    } on http.ClientException {
      throw Failure(
        'No se pudo conectar. Revisa Apache y la dirección de la API.',
      );
    } on FormatException {
      throw Failure(
        'La dirección no devolvió JSON. Comprueba la ruta a index.php.',
      );
    }
  }
}
