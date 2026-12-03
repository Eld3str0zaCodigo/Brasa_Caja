part of 'workspace.dart';

Widget productImage(String value) {
  const height = 140.0;
  Widget placeholder() => const SizedBox(
    height: height,
    child: Center(child: Icon(Icons.restaurant, size: 42)),
  );
  Widget fallback(BuildContext c, Object e, StackTrace? s) => placeholder();
  if (value.isEmpty) return placeholder();
  if (value.startsWith('data:')) {
    return Image.memory(
      base64Decode(value.split(',').last),
      height: height,
      fit: BoxFit.cover,
      errorBuilder: fallback,
    );
  }
  if (value.startsWith('https://')) {
    return Image.network(
      value,
      height: height,
      fit: BoxFit.cover,
      errorBuilder: fallback,
    );
  }
  return Image.asset(
    'assets/$value.jpg',
    height: height,
    fit: BoxFit.cover,
    errorBuilder: fallback,
  );
}

extension _Catalog on _WorkspaceState {
  int? cents(String input) {
    final v = input.trim().replaceAll(',', '.');
    if (!RegExp(r'^\d{1,5}(\.\d{1,2})?$').hasMatch(v)) return null;
    return (double.parse(v) * 100).round();
  }

  Future<void> removeCategory(RowData category) async {
    final name = category['name'] as String;
    final affected = products.where((p) => p['category'] == name).toList();
    final destinations = categories.where((c) => c['name'] != name).toList();
    String? destination;
    var retire = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text('¿Eliminar $name?'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (affected.isEmpty)
                const Text('La categoría está vacía.')
              else ...[
                Text(affected.map((p) => p['name']).join(', ')),
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Retirar estos productos de la carta'),
                  subtitle: const Text('Los pedidos y ventas se conservan.'),
                  value: retire,
                  onChanged: (v) => refresh(() => retire = v == true),
                ),
                if (!retire && destinations.isNotEmpty)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Mover productos a'),
                    value: destination,
                    items: [
                      for (final c in destinations)
                        DropdownMenuItem<String>(value: c['name'], child: Text(c['name'])),
                    ],
                    onChanged: (v) => refresh(() => destination = v),
                  ),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: affected.isEmpty || retire || destination != null ? () => Navigator.pop(ctx, true) : null,
              child: Text(affected.isEmpty ? 'Eliminar categoría' : retire ? 'Retirar productos y eliminar categoría' : 'Mover y eliminar'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) {
      await mutate('removeCategory', {
        'name': name,
        if (retire) 'retire_products': true,
        if (!retire && destination != null) 'destination': destination,
        'products': affected.map((p) => numOf(p['id'])).toList()..sort(),
      });
    }
  }

  Future<void> confirmRemoval(String action, RowData item, String detail) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("¿Retirar ${item['name']}?"),
        content: Text(detail),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Retirar')),
        ],
      ),
    );
    if (confirmed == true && mounted) await mutate(action, {'id': item['id']});
  }

  Future<void> editCategory([RowData? c]) async {
    var name = c?['name'] as String? ?? '',
        visible = c == null || numOf(c['visible']) == 1;
    final feedback = FormFeedback();
    final result = await showDialog<RowData>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, refresh) => AlertDialog(
                  title: Text(
                    c == null ? 'Crear categoría' : 'Editar categoría',
                  ),
                  scrollable: true,
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      feedback.entry('Nombre', name, (v) => name = v),
                      SwitchListTile(
                        title: const Text('Mostrar en caja'),
                        value: visible,
                        onChanged: (v) => refresh(() => visible = v),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (!feedback.check(refresh, {
                          'Nombre':
                              name.trim().isEmpty
                                  ? 'Escribe el nombre de la categoría.'
                                  : null,
                        })) {
                          return;
                        }
                        Navigator.pop(ctx, {
                          'name': name,
                          'visible': visible,
                          if (c != null) 'old': c['name'],
                        });
                      },
                      child: const Text('Guardar'),
                    ),
                  ],
                ),
          ),
    );
    if (result != null) await mutate('category', result);
  }

  String formOf(String name) =>
      categories.where((c) => c['name'] == name).firstOrNull?['form'] ?? 'unit';
  Iterable<RowData> get recipeIngredients => ingredients.where(
    (i) =>
        numOf(i['stock_only'] ?? 0) == 0 && numOf(i['packaged'] ?? 0) == 0 && addonOf(i['id'])?['kind'] != 'Crema',
  );
  List<RowData> get addons => rows(data!['addons']);
  RowData? addonOf(int id) =>
      addons.where((a) => a['ingredient_id'] == id).firstOrNull;

  Future<void> editIngredient([RowData? i, String kind = 'Ingrediente']) async {
    final addon = i == null ? null : addonOf(i['id']);
    var name = i?['name'] ?? '',
        stock = '0',
        minimum = "${i?['minimum'] ?? 0}",
        unit = i?['unit'] ?? 'porciones';
    var fee = (numOf(addon?['price'] ?? 0) / 100).toStringAsFixed(2),
        discount = (numOf(i?['deduction'] ?? 0) / 100).toStringAsFixed(2);
    var asExtra =
        addon?['kind'] == 'Extra' && numOf(addon?['enabled'] ?? 0) == 1;
    var allBurgers = numOf(i?['burger_default'] ?? 0) == 1;
    String newPrice = addon == null ? '' : fee;
    var enabled = (addon?['enabled'] ?? 1) == 1;
    final sauce = kind == 'Crema', extra = kind == 'Extra';
    final feedback = FormFeedback();
    final result = await showDialog<RowData>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, refresh) => AlertDialog(
                  title: Text(
                    "${i == null ? 'Crear' : 'Editar'} ${kind.toLowerCase()}",
                  ),
                  content: SizedBox(
                    width: 410,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 14,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          feedback.entry('Nombre', name, (v) => name = v),
                          if (sauce)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Disponible en hamburguesas'),
                              value: enabled,
                              onChanged: (v) => refresh(() => enabled = v),
                            ),
                          if (extra)
                            feedback.entry(
                              'Precio del extra',
                              fee,
                              (v) => fee = v,
                            ),
                          if (!extra && !sauce) ...[
                            feedback.entry('Unidad', unit, (v) => unit = v),
                            feedback.entry(
                              'Descuento al retirar una unidad',
                              discount,
                              (v) => discount = v,
                            ),
                          ],
                          if (!sauce && !extra) ...[
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Ofrecer como extra'),
                              value: asExtra,
                              onChanged: (v) => refresh(() => asExtra = v),
                            ),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Incluir en todas las hamburguesas',
                              ),
                              subtitle: const Text(
                                'Añade una unidad a las recetas actuales y la sugiere en las nuevas. Al desmarcar, las recetas actuales conservan el ingrediente.',
                              ),
                              value: allBurgers,
                              onChanged: (v) => refresh(() => allBurgers = v!),
                            ),
                          ],
                          if (!sauce && !extra && asExtra)
                            feedback.entry(
                              'Precio como extra (opcional)',
                              newPrice,
                              (v) => newPrice = v,
                            ),
                          if (!sauce && i == null)
                            feedback.entry(
                              'Stock inicial',
                              stock,
                              (v) => stock = v,
                            ),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: () {
                        final qty = int.tryParse(stock),
                            min = int.tryParse(minimum),
                            d = cents(discount),
                            f = cents(fee);
                        if (!feedback.check(refresh, {
                          'Nombre':
                              name.trim().isEmpty ? 'Escribe un nombre.' : null,
                          'Precio del extra':
                              extra && f == null
                                  ? 'Ingresa un precio válido.'
                                  : null,
                          'Unidad':
                              unit.trim().isEmpty
                                  ? 'Indica la unidad de inventario.'
                                  : null,
                          'Descuento al retirar una unidad':
                              d == null ? 'Ingresa un importe válido.' : null,
                          'Precio como extra (opcional)':
                              asExtra &&
                                      newPrice.trim().isNotEmpty &&
                                      cents(newPrice) == null
                                  ? 'Ingresa un precio válido.'
                                  : null,
                          'Stock inicial':
                              qty == null || qty < 0 || qty > 9999
                                  ? 'Ingresa entre 0 y 9999.'
                                  : null,
                          'Alerta de stock mínimo':
                              min == null || min < 0 || min > 9999
                                  ? 'Ingresa entre 0 y 9999.'
                                  : null,
                        })) {
                          return;
                        }
                        Navigator.pop(ctx, {
                          'name': name,
                          'stock': qty,
                          'unit': unit,
                          if (asExtra && newPrice.trim().isNotEmpty)
                            'fee': cents(newPrice),
                          if (i == null) 'minimum': min,
                          'deduction': sauce ? 0 : d,
                          if (i != null) 'id': i['id'],
                          if (!extra && !sauce) ...{
                            'as_extra': asExtra,
                            'all_burgers': allBurgers,
                          },
                          if (extra || sauce) ...{
                            'kind': kind,
                            'fee': sauce ? 0 : f,
                            'enabled': enabled,
                          },
                        });
                      },
                      child: const Text('Guardar'),
                    ),
                  ],
                ),
          ),
    );
    if (result != null) await mutate('ingredient', result);
  }

  Future<void> createStockItem() async {
    var name = '', unit = 'unidades', quantity = '0', minimum = '0';
    final feedback = FormFeedback();
    final result = await showDialog<RowData>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Nuevo artículo de stock'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              feedback.entry('Nombre', name, (v) => name = v),
              feedback.entry('Unidad', unit, (v) => unit = v),
              feedback.entry('Stock inicial', quantity, (v) => quantity = v),
              feedback.entry('Mínimo', minimum, (v) => minimum = v),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () {
                final qty = int.tryParse(quantity), min = int.tryParse(minimum);
                if (feedback.check(refresh, {
                  'Nombre': name.trim().isEmpty ? 'Escribe el nombre del artículo.' : null,
                  'Unidad': unit.trim().isEmpty ? 'Indica cómo se cuenta el artículo.' : null,
                  'Stock inicial': qty == null || qty < 0 || qty > 9999 ? 'Ingresa entre 0 y 9999.' : null,
                  'Mínimo': min == null || min < 0 || min > 9999 ? 'Ingresa entre 0 y 9999.' : null,
                })) {
                  Navigator.pop(ctx, {'name': name, 'unit': unit, 'stock': qty, 'minimum': min});
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted) await mutate('stockItem', result);
  }

  Future<void> editProduct(String category, [RowData? p]) async {
    var form = p?['form'] as String? ?? formOf(category);
    var burger = form == 'burger', drink = form == 'drink';
    var name = p?['name'] as String? ?? '',
        price = p == null ? '' : (numOf(p['price']) / 100).toStringAsFixed(2),
        photo = p?['photo'] as String? ?? '';
    final previousVolume = p?['volume'] as String? ?? '';
    final parsed = RegExp(
      r'^([0-9]+(?:[.,][0-9]+)?)\s*(ml|oz)$',
      caseSensitive: false,
    ).firstMatch(previousVolume.trim());
    var amount = parsed?.group(1) ?? '',
        measure = parsed?.group(2)?.toLowerCase() ?? 'ml',
        temperature = p?['temperature'] as String? ?? 'Ambas',
        stock = '0',
        error = '';
    final amounts =
        p == null
            ? <int, int>{
              for (final i in recipeIngredients)
                if (numOf(i['burger_default'] ?? 0) == 1) numOf(i['id']): 1,
            }
            : recipe(p['id'], '');
    final feedback = FormFeedback();
    final result = await showDialog<RowData>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, refresh) => AlertDialog(
                  title: Text("${p == null ? 'Crear' : 'Editar'} · $category"),
                  content: SizedBox(
                    width: 430,
                    child: SingleChildScrollView(
                      child: Column(
                        spacing: 14,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (p != null)
                            DropdownButtonFormField<String>(
                              value: category,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Categoría de caja'),
                              items: [
                                for (final c in categories)
                                  DropdownMenuItem<String>(value: c['name'], child: Text(c['name'])),
                              ],
                              onChanged: (v) => refresh(() => category = v!),
                            ),
                          if (p == null)
                            DropdownButtonFormField<String>(
                              value: form,
                              decoration: const InputDecoration(
                                labelText: 'Tipo de producto',
                              ),
                              items: [
                                for (final e
                                    in const {
                                      'burger': 'Hamburguesa',
                                      'drink': 'Bebida',
                                      'side': 'Acompañamiento',
                                      'unit': 'Otro producto por unidad',
                                    }.entries)
                                  DropdownMenuItem(
                                    value: e.key,
                                    child: Text(e.value),
                                  ),
                              ],
                              onChanged:
                                  (v) => refresh(() {
                                    form = v!;
                                    burger = form == 'burger';
                                    drink = form == 'drink';
                                  }),
                            ),
                          feedback.entry('Nombre', name, (v) => name = v),
                          feedback.entry('Precio', price, (v) => price = v),
                          if (drink) ...[
                            if (parsed == null && previousVolume.isNotEmpty)
                              Text('Contenido registrado: $previousVolume'),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    key: feedback.anchor('Contenido'),
                                    initialValue: amount,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: InputDecoration(
                                      errorText: feedback.error('Contenido'),
                                      labelText: 'Contenido',
                                    ),
                                    onChanged: (v) => amount = v,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                SegmentedButton<String>(
                                  segments: const [
                                    ButtonSegment(
                                      value: 'ml',
                                      label: Text('ml'),
                                    ),
                                    ButtonSegment(
                                      value: 'oz',
                                      label: Text('oz'),
                                    ),
                                  ],
                                  selected: {measure},
                                  showSelectedIcon: false,
                                  onSelectionChanged:
                                      (v) => refresh(() => measure = v.single),
                                ),
                              ],
                            ),
                            DropdownButtonFormField<String>(
                              decoration: const InputDecoration(
                                labelText: 'Temperatura disponible',
                              ),
                              value: temperature,
                              items: [
                                for (final t in [
                                  'Ambas',
                                  'Helada',
                                  'Sin helar',
                                ])
                                  DropdownMenuItem(value: t, child: Text(t)),
                              ],
                              onChanged: (v) => refresh(() => temperature = v!),
                            ),
                          ],
                          if (!burger && p == null)
                            feedback.entry(
                              'Stock inicial (unidades)',
                              stock,
                              (v) => stock = v,
                            ),
                          if (burger) ...[
                            Text(
                              key: feedback.anchor('Receta'),
                              feedback.error('Receta') ??
                                  'Ingredientes de la hamburguesa',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                for (final i in recipeIngredients)
                                  FilterChip(
                                    label: Text(i['name']),
                                    selected: amounts.containsKey(i['id']),
                                    onSelected:
                                        (v) => refresh(() {
                                          if (v) {
                                            amounts[i['id']] = 1;
                                          } else {
                                            amounts.remove(i['id']);
                                          }
                                        }),
                                  ),
                              ],
                            ),
                            for (final id in amounts.keys)
                              Row(
                                children: [
                                  Expanded(child: Text(ingredientName(id))),
                                  IconButton(
                                    onPressed:
                                        amounts[id]! > 1
                                            ? () => refresh(
                                              () =>
                                                  amounts[id] =
                                                      amounts[id]! - 1,
                                            )
                                            : null,
                                    icon: const Icon(Icons.remove),
                                  ),
                                  Text('${amounts[id]}'),
                                  IconButton(
                                    onPressed:
                                        () => refresh(
                                          () => amounts[id] = amounts[id]! + 1,
                                        ),
                                    icon: const Icon(Icons.add),
                                  ),
                                ],
                              ),
                          ],
                          if (photo.isNotEmpty)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: productImage(photo),
                            ),
                          if (canPickPhoto)
                            OutlinedButton.icon(
                              onPressed: () async {
                                try {
                                  final f = await pickPhoto();
                                  if (ctx.mounted && f != null) {
                                    refresh(() => photo = f);
                                  }
                                } catch (e) {
                                  if (ctx.mounted) {
                                    refresh(() => error = e.toString());
                                  }
                                }
                              },
                              icon: const Icon(
                                Icons.add_photo_alternate_outlined,
                              ),
                              label: Text(
                                photo.isEmpty ? 'Elegir foto' : 'Cambiar foto',
                              ),
                            ),
                          if (error.isNotEmpty)
                            Text(error, style: const TextStyle(color: ember)),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: () {
                        final number = amount.trim().replaceAll(',', '.');
                        final cost = cents(price), qty = int.tryParse(stock);
                        final invalidVolume =
                            number.isNotEmpty &&
                            (!RegExp(
                                  r'^\d{1,9}(?:\.\d{1,4})?$',
                                ).hasMatch(number) ||
                                double.parse(number) <= 0);
                        if (!feedback.check(refresh, {
                          'Nombre':
                              name.trim().isEmpty
                                  ? 'Escribe el nombre del producto.'
                                  : null,
                          'Precio':
                              cost == null || cost < 1
                                  ? 'Ingresa un precio mayor que cero.'
                                  : null,
                          'Contenido':
                              drink &&
                                      (invalidVolume ||
                                          number.isEmpty &&
                                              (p == null || parsed != null))
                                  ? 'Indica una cantidad mayor que cero y elige ml u oz.'
                                  : null,
                          'Stock inicial (unidades)':
                              qty == null || qty < 0 || qty > 9999
                                  ? 'Ingresa entre 0 y 9999.'
                                  : null,
                          'Receta':
                              burger && amounts.isEmpty
                                  ? 'Selecciona al menos un ingrediente para la receta.'
                                  : null,
                        })) {
                          return;
                        }
                        final volume =
                            drink && number.isNotEmpty
                                ? '$number $measure'
                                : (parsed == null ? previousVolume : '');
                        Navigator.pop(ctx, {
                          'category': category,
                          'form': form,
                          'name': name,
                          'price': cost,
                          'photo': photo,
                          'stock': qty,
                          'volume': volume,
                          'temperature': temperature,
                          'recipe': [
                            for (final e in amounts.entries)
                              {'id': e.key, 'qty': e.value},
                          ],
                          if (p != null) 'id': p['id'],
                        });
                      },
                      child: const Text('Guardar'),
                    ),
                  ],
                ),
          ),
    );
    if (result != null) await mutate('product', result);
  }
}
