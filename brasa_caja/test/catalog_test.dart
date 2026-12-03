import 'package:brasa_caja/api.dart';
import 'package:brasa_caja/workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class CatalogApi extends Api {
  @override
  Future<RowData> call(String action, [RowData? body]) async => {
    'categories': [
      {'name': 'Hamburguesas', 'visible': 1, 'form': 'burger'},
      {'name': 'Bebidas', 'visible': 1, 'form': 'drink'},
    ],
    'products': [
      {
        'id': 1,
        'name': 'Clásica',
        'category': 'Hamburguesas',
        'photo': 'clasica',
        'price': 1500,
      },
    ],
    'ingredients': [
      {
        'id': 2,
        'name': 'Carne',
        'unit': 'porciones',
        'available': 10,
        'deduction': 250,
        'reserved': 0,
        'minimum': 1,
        'stock': 10,
      },
    ],
    'recipes': [
      {'product_id': 1, 'ingredient_id': 2, 'qty': 1},
    ],
    'options': [
      {'product_id': 1, 'ingredient_id': 2, 'kind': 'Extra', 'price': 400},
    ],
    'orders': [],
    'addons': [],
  };
}

void main() {
  testWidgets('La receta se distingue del extra y el precio se actualiza', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Workspace(api: CatalogApi(), role: 'caja', name: 'Caja'),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Nuevo pedido'));
    await tap(find.byTooltip('Sumar Hamburguesas'));
    await tap(find.byTooltip('Sumar Hamburguesas'));
    await tap(find.text('Empezar pedido (2)'));
    await tap(find.widgetWithText(ChoiceChip, 'Clásica'));
    await tap(find.byTooltip('Agregar Carne'));
    await tap(find.byType(CheckboxListTile));
    await tap(find.text('Confirmar · S/ 16.50'));
    await tap(find.widgetWithText(ChoiceChip, 'Clásica'));
    await tap(find.text('Confirmar · S/ 15.00'));
    expect(find.textContaining('Ver comanda (2)'), findsOneWidget);
    expect(find.textContaining('S/ 31.50'), findsOneWidget);
    await tap(find.widgetWithText(ListTile, 'Clásica').first);
    await tap(find.byType(CheckboxListTile));
    await tap(find.text('Confirmar · S/ 19.00'));
    expect(find.textContaining('S/ 34.00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Administración separa cremas, bebidas y sus campos', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Workspace(
          api: CatalogApi(),
          role: 'admin',
          name: 'Administrador',
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await Scrollable.ensureVisible(tester.element(f), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Cremas'));
    await tap(find.text('Crear crema'));
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.text('Disponible en hamburguesas'), findsOneWidget);
    await tap(find.text('Cancelar'));
    await tap(find.byType(BackButton));
    await tap(find.text('Productos de la carta'));
    await tap(find.byType(DropdownButtonFormField<String>));
    await tap(find.text('Bebidas').last);
    await tap(find.text('Crear producto'));
    expect(find.text('Stock inicial (unidades)'), findsOneWidget);
    expect(find.text('Contenido'), findsOneWidget);
    expect(find.text('Ingredientes de la hamburguesa'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
