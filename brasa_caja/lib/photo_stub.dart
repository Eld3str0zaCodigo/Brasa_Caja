import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

bool get canPickPhoto => defaultTargetPlatform == TargetPlatform.android;

Future<String?> pickPhoto() async {
  const channel = MethodChannel('pe.brasacaja/product_photos');
  Map<String, dynamic>? file;
  try {
    file = await channel.invokeMapMethod<String, dynamic>('pick');
  } on PlatformException catch (e) {
    throw FormatException(e.message ?? 'No se pudo leer la foto.');
  }
  if (file == null) return null;
  final bytes = file['bytes'] as Uint8List;
  final mime = file['mime'] as String;
  return 'data:$mime;base64,${base64Encode(bytes)}';
}
