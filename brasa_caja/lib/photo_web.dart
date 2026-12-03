// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;

const canPickPhoto = true;
Future<String?> pickPhoto() async {
  final input =
      html.FileUploadInputElement()..accept = 'image/jpeg,image/png,image/webp';
  input.click();
  await input.onChange.first;
  if (input.files?.isEmpty ?? true) return null;
  final file = input.files!.first;
  if (file.size > 1000000) {
    throw const FormatException('La foto debe pesar hasta 1 MB.');
  }
  final reader = html.FileReader()..readAsDataUrl(file);
  await reader.onLoadEnd.first;
  return reader.result as String?;
}
