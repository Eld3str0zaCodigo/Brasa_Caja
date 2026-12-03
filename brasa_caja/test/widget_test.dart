import 'package:brasa_caja/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'El acceso permite configurar el servidor y protege la contraseña',
    (tester) async {
      await tester.pumpWidget(const BrasaApp());
      await tester.pumpAndSettle();
      expect(find.text('Iniciar sesión'), findsOneWidget);
      final fields =
          tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(fields[1].obscureText, isTrue);
      await tester.ensureVisible(find.text('Conexión con el servidor'));
      await tester.tap(find.text('Conexión con el servidor'));
      await tester.pumpAndSettle();
      expect(find.text('URL de la API'), findsOneWidget);
    },
  );
}
