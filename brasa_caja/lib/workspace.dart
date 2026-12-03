import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'api.dart';
import 'form_feedback.dart';
import 'photo_stub.dart' if (dart.library.html) 'photo_web.dart';
import 'main.dart' show cream, ember, ink;

part 'catalog.dart';

const tabs = ['Caja', 'Cocina', 'Administración', 'Ventas'];
const tabIcons = [
  Icons.point_of_sale_outlined,
  Icons.soup_kitchen_outlined,
  Icons.inventory_2_outlined,
  Icons.receipt_long_outlined,
];
const headings = [
  'Caja',
  'Pedidos en cocina',
  'Administración',
  'Resumen de ventas',
];

class Workspace extends StatefulWidget {
  final Api api;
  final String role, name;
  const Workspace({
    super.key,
    required this.api,
    required this.role,
    required this.name,
  });
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> with WidgetsBindingObserver {
  late final List<int> allowed = switch (widget.role) {
    'cocina' => [1],
    'caja' => [0, 1],
    _ => [2, 3],
  };
  late int tab = allowed.first;
  RowData? data;
  final slots = <String>[];
  final counts = <String, int>{};
  bool startingOrder = false, draftPaused = false;
  int activeSlot = -1;
  int? picked;
  final choices = <int>[];
  String drinkTemp = '', adminSection = 'Inicio', listCategory = '';
  final cart = <String, int>{}, keys = <String, String>{};
  final customer = TextEditingController(), note = TextEditingController();
  String channel = 'Salón', category = 'Todo', stage = 'Activos', error = '';
  DateTime? selectedDay;
  bool busy = false, fetching = false;
  int version = 0;
  Timer? timer;
  final revision = ValueNotifier<int>(0);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
    timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!busy && !fetching) load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy && !fetching) load();
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    revision.dispose();
    customer.dispose();
    note.dispose();
    super.dispose();
  }

  List<RowData> get products => rows(data!['products']);
  List<RowData> get ingredients => rows(data!['ingredients']);
  List<RowData> get orders => rows(data!['orders']);
  RowData product(int id) => products.firstWhere((p) => p['id'] == id);
  String cartSignature(String key) {
    final parts = key.split(':'), id = int.parse(parts.first), extra = parts[1];
    return jsonEncode([
      product(id)['category'],
      lineLabel(id, extra),
      unit(id, extra),
      recipe(id, extra).entries.map((e) => [e.key, e.value]).toList(),
    ]);
  }

  void toast(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(s)));
    }
  }

  Future<void> load() async {
    final turn = ++version;
    fetching = true;
    try {
      final d = await widget.api.call('state');
      if (mounted && turn == version) {
        setState(() {
          final old = {for (final key in cart.keys) key: cartSignature(key)};
          final previousReady =
              data == null
                  ? <int>{}
                  : readyOrders.map((o) => numOf(o['id'])).toSet();
          data = d;
          if (widget.role == 'caja') {
            final newlyReady = readyOrders.where(
              (o) => !previousReady.contains(numOf(o['id'])),
            );
            if (newlyReady.isNotEmpty) {
              toast(
                'Listo para recojo: ${newlyReady.map((o) => "#${o['id']} · ${o['customer']}").join(', ')}',
              );
            }
          }
          final productIds = products.map((p) => numOf(p['id'])).toSet();
          if (!productIds.contains(picked) ||
              picked != null && activeSlot >= 0 && activeSlot < slots.length &&
                  product(picked!)['category'] != slots[activeSlot]) {
            picked = null;
            choices.clear();
          }
          if (picked != null) {
            final validOptions =
                options(picked!).map((o) => numOf(o['ingredient_id'])).toSet();
            final included = recipe(picked!, '').keys.toSet();
            choices.removeWhere(
              (k) => k > 0 ? !validOptions.contains(k) : !included.contains(-k),
            );
          }
          final outdated =
              cart.keys
                  .where(
                    (k) =>
                        !productIds.contains(int.parse(k.split(':').first)) ||
                        old.containsKey(k) && old[k] != cartSignature(k),
                  )
                  .toList();
          for (final k in outdated) {
            cart.remove(k);
          }
          if (outdated.isNotEmpty) {
            toast(
              'Cambió la receta o el precio. Vuelve a seleccionar el producto.',
            );
          }
          final visible =
              categories
                  .where((c) => numOf(c['visible']) == 1)
                  .map((c) => c['name'])
                  .toSet();
          counts.removeWhere((c, _) => !visible.contains(c));
          for (var n = slots.length - 1; n >= 0; n--) {
            if (!visible.contains(slots[n])) {
              removeSlot(n);
              toast('Una categoría cambió. Revisa las unidades del pedido.');
            }
          }
          error = '';
        });
        revision.value++;
      }
    } catch (e) {
      if (mounted && turn == version) {
        setState(() => error = e.toString());
        if (e is Failure && e.code == 401) {
          timer?.cancel();
          Navigator.of(context).popUntil((r) => r.isFirst);
        }
      }
    } finally {
      if (turn == version) fetching = false;
    }
  }

  String mutationError = '';
  Future<bool> mutate(String action, RowData body) async {
    if (busy) return false;
    final signature = action + jsonEncode(body);
    final key = keys.putIfAbsent(signature, keyForRequest);
    setState(() => busy = true);
    try {
      final result = await widget.api.call(action, {
        ...body,
        'request_key': key,
      });
      keys.remove(signature);
      await load();
      toast(result['message']);
      return true;
    } catch (e) {
      mutationError = e.toString();
      toast(mutationError);
      if (e is Failure && e.code != 0) keys.remove(signature);
      await load();
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Map<int, int> recipe(int id, String extra) {
    final result = <int, int>{
      for (final r in rows(data!['recipes']))
        if (r['product_id'] == id) numOf(r['ingredient_id']): numOf(r['qty']),
    };
    for (final k in selected(extra).where((k) => k < 0)) {
      result.remove(-k);
    }
    for (final k in selected(extra).where((k) => k > 0)) {
      if (addonOf(k)?['kind'] != 'Crema') result[k] = (result[k] ?? 0) + 1;
    }
    return result;
  }

  Map<int, int> remainingStock({int? exceptSlot}) {
    final left = {
      for (final i in ingredients) numOf(i['id']): numOf(i['available']),
    };
    for (final e in cart.entries) {
      final parts = e.key.split(':');
      if (exceptSlot != null && parts.last == exceptSlot.toString()) continue;
      recipe(
        int.parse(parts[0]),
        parts[1],
      ).forEach((k, n) => left[k] = (left[k] ?? 0) - n * e.value);
    }
    return left;
  }

  Map<int, int> optionCounts(String extra) {
    final result = <int, int>{};
    for (final k in selected(extra).where((k) => k > 0)) {
      result[k] = (result[k] ?? 0) + 1;
    }
    return result;
  }

  int unit(int id, String extra) =>
      max(
        0,
        numOf(product(id)['price']) -
            recipe(id, '').entries
                .where((e) => selected(extra).contains(-e.key))
                .fold<int>(0, (v, e) => v + e.value * deduction(e.key)),
      ) +
      options(id)
          .where((o) => selected(extra).contains(o['ingredient_id']))
          .fold<int>(
            0,
            (v, o) =>
                v +
                numOf(o['price']) *
                    (optionCounts(extra)[o['ingredient_id']] ?? 0),
          );
  int get total => cart.entries.fold(0, (sum, e) {
    final k = e.key.split(':');
    return sum + unit(int.parse(k[0]), k[1]) * e.value;
  });
  List<int> selected(String value) =>
      value.isEmpty ? [] : value.split(',').map(int.parse).toList();
  List<RowData> options(int id) =>
      rows(data!['options']).where((o) => o['product_id'] == id).toList();
  int deduction(int id) =>
      numOf(ingredients.firstWhere((i) => i['id'] == id)['deduction'] ?? 0);
  String ingredientName(dynamic id) =>
      ingredients.firstWhere((i) => i['id'] == id)['name'];
  String description(int id, String extra) => [
    for (final e in recipe(id, '').entries)
      selected(extra).contains(-e.key)
          ? 'Sin ${ingredientName(e.key)}'
          : '${e.value} × ${ingredientName(e.key)}',
    for (final o in options(id))
      if (selected(extra).contains(o['ingredient_id']))
        "${o['kind']} · ${(optionCounts(extra)[o['ingredient_id']] ?? 0) > 1 ? '${optionCounts(extra)[o['ingredient_id']]} × ' : ''}${ingredientName(o['ingredient_id'])}",
  ].join(', ');
  String lineLabel(int id, String extra) =>
      "${product(id)['name']} · ${description(id, extra)}";
  Widget title(String text) => Text(
    text,
    style: const TextStyle(
      fontSize: 29,
      fontWeight: FontWeight.w900,
      letterSpacing: -1.2,
      color: ink,
    ),
  );
  Widget panel(Widget child) => Container(
    padding: const EdgeInsets.all(16),
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xffe1ded2)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
  Widget pill(String label, {Color color = ink}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color.withAlpha(20),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );
  Widget empty(String msg) => panel(
    Padding(
      padding: const EdgeInsets.all(12),
      child: Center(child: Text(msg, textAlign: TextAlign.center)),
    ),
  );
  Widget chips(
    List<String> labels,
    String current,
    ValueChanged<String> select,
  ) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final s in labels)
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: ChoiceChip(
              showCheckmark: false,
              label: Text(s),
              selected: s == current,
              onSelected: (_) => select(s),
            ),
          ),
      ],
    ),
  );
  Iterable<MapEntry<String, int>> get orderedLines sync* {
    for (var i = 0; i < slots.length; i++) {
      final k = slotKey(i);
      if (k != null) yield MapEntry(k, cart[k]!);
    }
  }

  Future<void> checkout() async {
    final feedback = FormFeedback();
    bool sending = false;
    String warning = '';
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder:
          (ctx) => ValueListenableBuilder<int>(
            valueListenable: revision,
            builder:
                (_, __, ___) => StatefulBuilder(
                  builder: (context, rebuild) {
                    Future<void> send() async {
                      if (cart.length != slots.length) {
                        rebuild(
                          () =>
                              warning =
                                  'Vuelve al pedido para revisar las unidades pendientes.',
                        );
                        return;
                      }
                      if (!feedback.check(rebuild, {
                        'Cliente o mesa':
                            customer.text.trim().isEmpty
                                ? 'Escribe el nombre o número de mesa.'
                                : null,
                      })) {
                        return;
                      }
                      rebuild(() => sending = true);
                      final ok = await mutate('order', {
                        'customer': customer.text.trim(),
                        'channel': channel,
                        'note': note.text.trim(),
                        'items': [
                          for (final e in orderedLines)
                            {
                              'id': int.parse(e.key.split(':')[0]),
                              'temperature': e.key.split(':')[2],
                              'options': [
                                for (final entry
                                    in optionCounts(
                                      e.key.split(':')[1],
                                    ).entries)
                                  {'id': entry.key, 'qty': entry.value},
                              ],
                              'removed':
                                  selected(
                                    e.key.split(':')[1],
                                  ).where((k) => k < 0).map((k) => -k).toList(),
                              'label':
                                  lineLabel(
                                    int.parse(e.key.split(':')[0]),
                                    e.key.split(':')[1],
                                  ) +
                                  (e.key.split(':')[2].isEmpty
                                      ? ''
                                      : ', ${e.key.split(':')[2]}'),
                              'price': unit(
                                int.parse(e.key.split(':')[0]),
                                e.key.split(':')[1],
                              ),
                              'qty': e.value,
                            },
                        ],
                      });
                      if (!context.mounted) return;
                      if (ok) {
                        setState(() {
                          cart.clear();
                          startingOrder = false;
                          slots.clear();
                          counts.clear();
                          picked = null;
                          activeSlot = -1;
                          choices.clear();
                          customer.clear();
                          note.clear();
                          tab = 1;
                          stage = 'Activos';
                        });
                        Navigator.pop(context);
                      } else {
                        rebuild(() {
                          sending = false;
                          warning = mutationError;
                        });
                      }
                    }

                    return PopScope(
                      canPop: !sending,
                      child: AlertDialog(
                        title: const Text('Revisar comanda'),
                        content: SizedBox(
                          width: 390,
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final e in orderedLines)
                                  Builder(
                                    builder: (_) {
                                      final k = e.key.split(':');
                                      final id = int.parse(k[0]);
                                      final x = k[1];
                                      return ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        title: Text(
                                          lineLabel(id, x) +
                                              (k[2].isEmpty
                                                  ? ''
                                                  : ' · ${k[2]}'),
                                        ),
                                        subtitle: Text(
                                          money(unit(id, x) * e.value),
                                        ),
                                      );
                                    },
                                  ),
                                const Divider(),
                                Text(
                                  'Total   ${money(total)}',
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                TextField(
                                  enabled: !sending,
                                  key: feedback.anchor('Cliente o mesa'),
                                  controller: customer,
                                  onChanged: (_) => rebuild(() {}),
                                  maxLength: 60,
                                  decoration: InputDecoration(
                                    errorText: feedback.error('Cliente o mesa'),
                                    labelText: 'Cliente o mesa',
                                    prefixText:
                                        RegExp(
                                              r'^\d+$',
                                            ).hasMatch(customer.text.trim())
                                            ? 'Mesa '
                                            : null,
                                  ),
                                ),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    for (final s in ['Salón', 'Para llevar'])
                                      ChoiceChip(
                                        label: Text(s),
                                        selected: channel == s,
                                        onSelected:
                                            sending
                                                ? null
                                                : (_) =>
                                                    rebuild(() => channel = s),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  enabled: !sending,
                                  controller: note,
                                  maxLength: 180,
                                  decoration: const InputDecoration(
                                    labelText: 'Nota para cocina (opcional)',
                                  ),
                                ),
                                if (warning.isNotEmpty)
                                  Text(
                                    warning,
                                    style: const TextStyle(color: ember),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed:
                                sending ? null : () => Navigator.pop(context),
                            child: const Text('Volver'),
                          ),
                          FilledButton(
                            onPressed: sending || cart.isEmpty ? null : send,
                            child: Text(
                              sending ? 'Enviando…' : 'Enviar a cocina',
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
          ),
    );
  }

  List<RowData> get categories => rows(data!['categories']);
  String? slotKey(int slot) =>
      cart.keys.where((k) => k.split(':').last == '$slot').firstOrNull;
  void openSlot(int n) {
    activeSlot = n;
    final parts = slotKey(n)?.split(':');
    picked = parts == null ? null : int.parse(parts.first);
    choices.clear();
    if (parts != null) choices.addAll(selected(parts[1]));
    drinkTemp = parts == null ? '' : parts[2];
  }

  Iterable<RowData> get readyOrders =>
      orders.where((o) => o['status'] == 'Listo');

  void goBack() {
    if (busy) return;
    setState(() {
      if (tab != allowed.first) {
        tab = allowed.first;
      } else if (tab == 2 && adminSection != 'Inicio') {
        adminSection = 'Inicio';
      } else if (tab == 0 && activeSlot >= 0 && !draftPaused) {
        openSlot(-1);
      } else if (tab == 0 &&
          (startingOrder || slots.isNotEmpty) &&
          !draftPaused) {
        draftPaused = true;
      } else if (tab == 1 && stage != 'Activos') {
        stage = 'Activos';
      }
    });
  }

  Widget register() {
    if (draftPaused) {
      return FilledButton.icon(
        onPressed: () => setState(() => draftPaused = false),
        icon: const Icon(Icons.edit_note),
        label: const Text('Continuar pedido'),
      );
    }
    final active =
        categories
            .where(
              (c) =>
                  numOf(c['visible']) == 1 &&
                  products.any((p) => p['category'] == c['name']),
            )
            .toList();
    if (slots.isEmpty && !startingOrder) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.receipt_long, color: Color(0xffffad7f), size: 34),
            const SizedBox(height: 14),
            const Text(
              'Tomar un pedido',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Anota las cantidades y prepara cada unidad con las indicaciones del cliente.',
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () => setState(() => startingOrder = true),
              icon: const Icon(Icons.add),
              label: const Text('Nuevo pedido'),
            ),
          ],
        ),
      );
    }
    if (slots.isEmpty) {
      final n = counts.values.fold(0, (a, b) => a + b);
      return panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Nuevo pedido',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const Text('Indica cuántas unidades te pidió el cliente.'),
            for (final c in active)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(c['name']),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Quitar unidad',
                      onPressed:
                          (counts[c['name']] ?? 0) > 0
                              ? () => setState(
                                () =>
                                    counts[c['name']] = counts[c['name']]! - 1,
                              )
                              : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text('${counts[c['name']] ?? 0}'),
                    IconButton(
                      tooltip: 'Sumar ${c['name']}',
                      onPressed:
                          n >= 50
                              ? null
                              : () => setState(
                                () =>
                                    counts[c['name']] =
                                        (counts[c['name']] ?? 0) + 1,
                              ),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
              ),
            FilledButton(
              onPressed:
                  n == 0
                      ? null
                      : () => setState(() {
                        for (final c in active) {
                          slots.addAll(
                            List.filled(counts[c['name']] ?? 0, c['name']),
                          );
                        }
                        openSlot(0);
                      }),
              child: Text('Empezar pedido ($n)'),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int n = 0; n < slots.length; n++)
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(child: Text('${n + 1}')),
                  title: Text(
                    slotKey(n) == null
                        ? slots[n]
                        : product(int.parse(slotKey(n)!.split(':')[0]))['name'],
                  ),
                  subtitle: Text(
                    slotKey(n) == null
                        ? 'Por elegir'
                        : slotSummary(slotKey(n)!),
                  ),
                  trailing: Icon(
                    activeSlot == n ? Icons.expand_less : Icons.edit_outlined,
                  ),
                  onTap: () => setState(() => openSlot(n)),
                ),
                if (activeSlot == n) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final p in products.where(
                        (p) => p['category'] == slots[n],
                      ))
                        ChoiceChip(
                          avatar: (p['photo'] ?? '') == '' ? null : ClipOval(
                            child: SizedBox.square(dimension: 28, child: productImage(p['photo'])),
                          ),
                          label: Text(p['name']),
                          selected: picked == p['id'],
                          onSelected:
                              (_) => setState(() {
                                picked = p['id'];
                                choices.clear();
                                drinkTemp =
                                    p['temperature'] == 'Sin helar'
                                        ? 'Sin helar'
                                        : 'Helada';
                              }),
                        ),
                    ],
                  ),
                  if (picked != null) ...configuration(n, product(picked!)),
                  TextButton.icon(
                    onPressed: () => removeSlot(n),
                    icon: const Icon(Icons.remove_shopping_cart_outlined),
                    label: const Text('Quitar esta unidad'),
                  ),
                ],
              ],
            ),
          ),
        TextButton.icon(
          onPressed: () async {
            final yes = await showDialog<bool>(
              context: context,
              builder:
                  (c) => AlertDialog(
                    title: const Text('¿Descartar este pedido?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('Volver'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('Descartar'),
                      ),
                    ],
                  ),
            );
            if (yes == true && mounted) {
              setState(() {
                slots.clear();
                cart.clear();
                startingOrder = false;
                counts.clear();
                openSlot(-1);
                customer.clear();
                note.clear();
              });
            }
          },
          icon: const Icon(Icons.close),
          label: const Text('Descartar pedido'),
        ),
      ],
    );
  }

  void removeSlot(int n) => setState(() {
    final remaining = <String, int>{};
    for (final e in cart.entries) {
      final parts = e.key.split(':');
      final index = int.parse(parts.last);
      if (index == n) continue;
      if (index > n) parts[parts.length - 1] = (index - 1).toString();
      remaining[parts.join(':')] = e.value;
    }
    cart
      ..clear()
      ..addAll(remaining);
    final c = slots.removeAt(n);
    if (counts.containsKey(c)) counts[c] = max(0, counts[c]! - 1);
    openSlot(
      List.generate(
        slots.length,
        (i) => i,
      ).firstWhere((i) => slotKey(i) == null, orElse: () => -1),
    );
  });
  String slotSummary(String key) {
    final k = key.split(':'), id = int.parse(k.first);
    return [
      description(id, k[1]),
      if (k[2].isNotEmpty) k[2],
      money(unit(id, k[1])),
    ].join(' · ');
  }

  List<Widget> configuration(int slot, RowData p) {
    final id = numOf(p['id']), form = p['form'] ?? formOf(p['category']);
    final extra = (choices.toList()..sort()).join(',');
    final available = remainingStock(exceptSlot: slot),
        needs = recipe(id, extra);
    final missing =
        needs.entries.where((e) => e.value > (available[e.key] ?? 0)).toList();
    final canAdd = needs.isNotEmpty && missing.isEmpty;
    return [
      const Divider(),
      if (form == 'burger') ...[
        const Text(
          'Ingredientes incluidos',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        for (final e in recipe(id, '').entries)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(ingredientName(e.key)),
            subtitle: Text(
              '× ${e.value} · Retirar − ${money(deduction(e.key) * e.value)}',
            ),
            value: !choices.contains(-e.key),
            onChanged:
                (v) => setState(() {
                  if (v == true) {
                    choices.remove(-e.key);
                  } else {
                    choices.add(-e.key);
                  }
                }),
          ),
        for (final kind in ['Crema', 'Extra']) ...[
          if (options(id).any((o) => o['kind'] == kind))
            Text(
              kind == 'Crema' ? 'Cremas' : 'Extras',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 5,
            children: [
              for (final o in options(id).where((o) => o['kind'] == kind))
                if (kind == 'Extra')
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          "${ingredientName(o['ingredient_id'])} · + ${money(numOf(o['price']))}",
                        ),
                      ),
                      IconButton(
                        tooltip: "Quitar ${ingredientName(o['ingredient_id'])}",
                        onPressed:
                            choices.contains(o['ingredient_id'])
                                ? () => setState(
                                  () => choices.remove(o['ingredient_id']),
                                )
                                : null,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      Text('${optionCounts(extra)[o['ingredient_id']] ?? 0}'),
                      IconButton(
                        tooltip:
                            "Agregar ${ingredientName(o['ingredient_id'])}",
                        onPressed:
                            (optionCounts(extra)[o['ingredient_id']] ?? 0) < 99
                                ? () => setState(
                                  () => choices.add(o['ingredient_id']),
                                )
                                : null,
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  )
                else
                  FilterChip(
                    label: Text(
                      "${ingredientName(o['ingredient_id'])}${kind == 'Extra' ? ' + ${money(numOf(o['price']))}' : ''}",
                    ),
                    selected: choices.contains(o['ingredient_id']),
                    onSelected:
                        (v) => setState(() {
                          if (v) {
                            choices.add(o['ingredient_id']);
                          } else {
                            choices.remove(o['ingredient_id']);
                          }
                        }),
                  ),
            ],
          ),
        ],
      ] else if (form == 'drink') ...[
        if ((p['volume'] ?? '') != '') Text(p['volume']),
        Wrap(
          spacing: 8,
          children: [
            for (final t in ['Helada', 'Sin helar'])
              if ((p['temperature'] ?? 'Ambas') == 'Ambas' ||
                  p['temperature'] == t)
                ChoiceChip(
                  label: Text(t),
                  selected: drinkTemp == t,
                  onSelected: (_) => setState(() => drinkTemp = t),
                ),
          ],
        ),
      ],
      const SizedBox(height: 12),
      if (missing.isNotEmpty)
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Falta stock para ${p['name']}",
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: ember,
                ),
              ),
              for (final m in missing)
                Text(
                  "${ingredientName(m.key)}: se necesitan ${m.value}, quedan ${max(0, available[m.key] ?? 0)}.",
                ),
              Text(
                form == 'burger'
                    ? 'Retira el ingrediente o reduce el extra. También puedes cambiar el producto.'
                    : 'Puedes elegir otro producto o quitar esta unidad.',
              ),
            ],
          ),
        ),
      if (needs.isEmpty)
        const Text('Selecciona al menos un ingrediente o extra.'),
      FilledButton(
        onPressed:
            !canAdd
                ? null
                : () => setState(() {
                  cart.remove(slotKey(slot));
                  cart['$id:$extra:${form == 'drink' ? drinkTemp : ''}:$slot'] =
                      1;
                  openSlot(
                    List.generate(
                      slots.length,
                      (i) => i,
                    ).firstWhere((i) => slotKey(i) == null, orElse: () => -1),
                  );
                }),
        child: Text(
          canAdd ? 'Confirmar · ${money(unit(id, extra))}' : 'Sin existencias',
        ),
      ),
    ];
  }

  Future<void> move(RowData o, String status) async {
    if (status == 'Cancelado') {
      final yes = await showDialog<bool>(
        context: context,
        builder:
            (ctx) => AlertDialog(
              title: Text("¿Cancelar pedido #${o['id']}?"),
              content: const Text(
                'Los ingredientes reservados volverán a estar disponibles.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Volver'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Cancelar pedido'),
                ),
              ],
            ),
      );
      if (yes != true) return;
    }
    await mutate('status', {'id': o['id'], 'status': status});
  }

  Widget ticket(RowData o, {bool actions = true}) {
    final s = o['status'];
    final isKitchen = widget.role != 'caja', isCash = widget.role != 'cocina';
    final card = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                "Pedido #${o['id']}",
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 20,
                ),
              ),
              pill(
                s,
                color:
                    s == 'Cancelado'
                        ? Colors.red.shade800
                        : Colors.green.shade800,
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            "${o['customer']} · ${o['channel']} · ${o['created_at'].toString().substring(11, 16)}",
          ),
          if (actions)
            const Row(
              children: [
                Icon(Icons.open_in_full, size: 16, color: ember),
                SizedBox(width: 6),
                Text(
                  'Abrir detalle',
                  style: TextStyle(color: ember, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          const Divider(),
          for (final l in rows(o['lines']))
            Text(
              "${l['qty']} × ${l['label']}   ·   ${money(numOf(l['price']) * numOf(l['qty']))}",
            ),
          if (o['note'] != '')
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text(
                "Nota: ${o['note']}",
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          const SizedBox(height: 7),
          Text(
            'Total  ${money(numOf(o['total']))}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          if (actions)
            Wrap(
              spacing: 8,
              children: [
                if ((s == 'Pendiente' || s == 'En preparación') && isKitchen ||
                    s == 'Listo' && isCash)
                  FilledButton(
                    onPressed:
                        busy
                            ? null
                            : () => move(
                              o,
                              s == 'Pendiente'
                                  ? 'En preparación'
                                  : s == 'En preparación'
                                  ? 'Listo'
                                  : 'Entregado',
                            ),
                    child: Text(
                      s == 'Pendiente'
                          ? 'Empezar preparación'
                          : s == 'En preparación'
                          ? 'Marcar listo'
                          : 'Entregar',
                    ),
                  ),
                if (s == 'Pendiente' && isCash)
                  TextButton(
                    onPressed: busy ? null : () => move(o, 'Cancelado'),
                    child: const Text('Cancelar'),
                  ),
              ],
            ),
        ],
      ),
    );
    if (!actions) return card;
    return InkWell(onTap: () => kitchenDetail(o), child: card);
  }

  Future<void> kitchenDetail(RowData initial) => showDialog<void>(
    context: context,
    builder:
        (ctx) => ValueListenableBuilder<int>(
          valueListenable: revision,
          builder: (_, __, ___) {
            final live =
                orders.where((v) => v['id'] == initial['id']).firstOrNull;
            final o = live ?? {...initial, 'status': 'Fuera de la cola activa'};
            return Dialog.fullscreen(
              child: Scaffold(
                appBar: AppBar(
                  title: Text("Pedido #${o['id']}"),
                  leading: IconButton(
                    tooltip: 'Cerrar detalle',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ),
                body: SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Text(
                        "${o['customer']} · ${o['channel']}",
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        "${o['status']} · ${o['created_at']}",
                        style: const TextStyle(fontSize: 20),
                      ),
                      if (o['note'].toString().isNotEmpty)
                        Card(
                          color: const Color(0xffffead8),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              "Nota: ${o['note']}",
                              style: const TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 16),
                      for (final l in rows(o['lines']))
                        Builder(
                          builder: (_) {
                            final label = l['label'].toString(),
                                pos = label.indexOf(' · ');
                            return panel(
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    "${l['qty']} × ${pos < 0 ? label : label.substring(0, pos)}",
                                    style: const TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (pos >= 0)
                                    Text(
                                      label.substring(pos + 3),
                                      style: const TextStyle(
                                        fontSize: 22,
                                        height: 1.45,
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
  );

  Widget kitchen() {
    final visible =
        orders
            .where(
              (o) =>
                  stage == 'Activos'
                      ? [
                        'Pendiente',
                        'En preparación',
                        'Listo',
                      ].contains(o['status'])
                      : o['status'] == stage,
            )
            .toList()
            .reversed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        chips(
          ['Activos', 'Pendiente', 'En preparación', 'Listo'],
          stage,
          (s) => setState(() => stage = s),
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty) empty('No hay pedidos en esta etapa.'),
        for (final o in visible) ticket(o),
      ],
    );
  }

  Future<void> editMinimum(RowData i) async {
    var value = i['minimum'].toString();
    final feedback = FormFeedback();
    final min = await showDialog<int>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, refresh) => AlertDialog(
                  title: Text("Stock mínimo · ${i['name']}"),
                  content: feedback.entry('Mínimo', value, (v) => value = v),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: () {
                        final n = int.tryParse(value);
                        if (feedback.check(refresh, {
                          'Mínimo':
                              n == null || n < 0 || n > 9999
                                  ? 'Ingresa entre 0 y 9999.'
                                  : null,
                        })) {
                          Navigator.pop(ctx, n);
                        }
                      },
                      child: const Text('Guardar'),
                    ),
                  ],
                ),
          ),
    );
    if (min != null) {
      await mutate('stockMinimum', {'id': i['id'], 'minimum': min});
    }
  }

  Future<void> replenish(RowData i, {bool use = false}) async {
    final operation = use ? 'Registrar uso' : 'Reponer';
    String input = '', warning = '';
    final qty = await showDialog<int>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (_, change) => AlertDialog(
                  title: Text("$operation · ${i['name']}"),
                  content: TextField(
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    onChanged: (v) => input = v,
                    decoration: InputDecoration(
                      labelText: "Cantidad (${i['unit']})",
                      errorText: warning.isEmpty ? null : warning,
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Volver'),
                    ),
                    FilledButton(
                      onPressed: () {
                        final n = int.tryParse(input);
                        if (n == null || n < 1 || n > 9999) {
                          change(() => warning = 'Ingresa entre 1 y 9999.');
                          return;
                        }
                        Navigator.pop(ctx, n);
                      },
                      child: Text(operation),
                    ),
                  ],
                ),
          ),
    );
    if (qty != null) await mutate(use ? 'stockUse' : 'restock', {'id': i['id'], 'qty': qty});
  }

  Future<void> deleteIngredient(RowData i) async {
    final affected = rows(data!['recipes'])
        .where((r) => r['ingredient_id'] == i['id'])
        .map((r) => product(numOf(r['product_id']))['name'])
        .join(', ');
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text("¿Eliminar ${i['name']}?"),
            content: Text(
              'Se retirará del inventario y de extras. Los pedidos anteriores conservarán su detalle.${affected.isEmpty ? '' : '\n\nRecetas afectadas: $affected.'}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Volver'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Eliminar'),
              ),
            ],
          ),
    );
    if (confirmed == true && mounted) {
      await mutate('removeIngredient', {'id': i['id']});
    }
  }

  Widget inventory() {
    final cat =
        categories.any((c) => c['name'] == listCategory)
            ? listCategory
            : (categories.where((c) => c['form'] == 'burger').firstOrNull ??
                    categories.firstOrNull)?['name']
                as String?;
    final low =
        ingredients
            .where(
              (i) =>
                  addonOf(i['id'])?['kind'] != 'Crema' &&
                  numOf(i['available']) <= numOf(i['minimum']),
            )
            .toList()
          ..sort(
            (a, b) => numOf(a['available']).compareTo(numOf(b['available'])),
          );
    final items = products.where((p) => p['category'] == cat);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (adminSection == 'Inicio' && low.isNotEmpty)
          Card(
            color: const Color(0xffffead8),
            child: ExpansionTile(
              key: const PageStorageKey<String>('admin-stock-alerts'),
              leading: const Icon(Icons.warning_amber_rounded, color: ember),
              title: Text('Alertas de stock (${low.length})'),
              subtitle: Text(low.take(3).map((i) => i['name']).join(', ')),
              children: [
                for (final i in low)
                  ListTile(
                    title: Text(i['name']),
                    subtitle: Text(
                      "Disponible: ${i['available']} ${i['unit']} · Mínimo: ${i['minimum']}",
                    ),
                    trailing: TextButton(
                      onPressed: busy ? null : () => replenish(i),
                      child: const Text('Reponer'),
                    ),
                  ),
              ],
            ),
          ),
        if (adminSection == 'Inicio') ...[
          for (final item in const [
            (
              'Carta',
              Icons.restaurant_menu,
              'Productos de la carta',
              'Hamburguesas, bebidas y acompañamientos',
            ),
            (
              'Ingredientes',
              Icons.restaurant_outlined,
              'Ingredientes',
              'Armar recetas y elegir qué se ofrece como extra',
            ),
            (
              'Stock general',
              Icons.inventory_2_outlined,
              'Stock general',
              'Existencias, reposiciones y mínimos',
            ),
            (
              'Extras',
              Icons.add_circle_outline,
              'Precios de extras',
              'Ajustar el recargo de los insumos en caja',
            ),
            (
              'Cremas',
              Icons.water_drop_outlined,
              'Cremas',
              'Elegir las salsas disponibles',
            ),
            (
              'Categorías',
              Icons.category_outlined,
              'Categorías',
              'Organizar los filtros de caja',
            ),
          ])
            Card(
              child: ListTile(
                leading: Icon(item.$2, color: ember),
                title: Text(item.$3),
                subtitle: Text(item.$4),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => adminSection = item.$1),
              ),
            ),
        ] else ...[
          if (adminSection == 'Carta' && cat == null)
            FilledButton.icon(
              onPressed: () => editCategory(),
              icon: const Icon(Icons.add),
              label: const Text('Crear la primera categoría'),
            )
          else if (adminSection == 'Carta' && cat != null) ...[
            DropdownButtonFormField<String>(
              decoration: const InputDecoration(
                labelText: 'Categoría del producto',
              ),
              value: cat,
              items: [
                for (final c in categories)
                  DropdownMenuItem(
                    value: c['name'] as String,
                    child: Text(c['name']),
                  ),
              ],
              onChanged: (v) => setState(() => listCategory = v!),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => editProduct(cat),
              icon: const Icon(Icons.add),
              label: const Text('Crear producto'),
            ),
            const SizedBox(height: 14),
            for (final p in items)
              panel(
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox(
                    width: 64,
                    height: 64,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: productImage(p['photo']),
                    ),
                  ),
                  title: Text(p['name']),
                  subtitle: Text(
                    [
                      money(numOf(p['price'])),
                      if ((p['volume'] ?? '') != '') p['volume'],
                    ].join(' · '),
                  ),
                  trailing: IconButton(
                    tooltip: 'Retirar producto',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: busy ? null : () => confirmRemoval('removeProduct', p,
                      'Dejará de aparecer en caja. Se conservarán sus ventas, pedidos y existencias.'),
                  ),
                  onTap: () => editProduct(cat, p),
                ),
              ),
          ] else if (adminSection == 'Cremas' || adminSection == 'Extras') ...[
            Text(
              adminSection == 'Cremas'
                  ? 'Disponibles para todas las hamburguesas'
                  : 'En Ingredientes, activa «Ofrecer como extra». Aquí puedes cambiar su precio.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            if (adminSection == 'Cremas')
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: Text(
                  adminSection == 'Cremas' ? 'Crear crema' : 'Crear extra',
                ),
                onPressed:
                    () => editIngredient(
                      null,
                      adminSection == 'Cremas' ? 'Crema' : 'Extra',
                    ),
              ),
            const SizedBox(height: 12),
            for (final a in addons.where(
              (a) =>
                  a['kind'] == (adminSection == 'Cremas' ? 'Crema' : 'Extra') &&
                  (adminSection == 'Cremas' || numOf(a['enabled']) == 1),
            ))
              panel(
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(ingredientName(a['ingredient_id'])),
                  subtitle: Text(
                    a['kind'] == 'Crema'
                        ? (a['enabled'] == 1 ? 'Disponible' : 'Agotada')
                        : money(numOf(a['price'])),
                  ),
                  trailing: IconButton(
                    tooltip: a['kind'] == 'Crema' ? 'Eliminar crema' : 'Retirar extra',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: busy ? null : () {
                      final item = ingredients.firstWhere((i) => i['id'] == a['ingredient_id']);
                      if (a['kind'] == 'Crema') {
                        deleteIngredient(item);
                      } else {
                        confirmRemoval('removeExtra', item, 'Dejará de ofrecerse como extra. El ingrediente seguirá en las recetas y en stock.');
                      }
                    },
                  ),
                  onTap:
                      () => editIngredient(
                        ingredients.firstWhere(
                          (i) => i['id'] == a['ingredient_id'],
                        ),
                        a['kind'],
                      ),
                ),
              ),
          ] else if (adminSection == 'Categorías') ...[
            FilledButton.icon(
              onPressed: () => editCategory(),
              icon: const Icon(Icons.add),
              label: const Text('Crear categoría'),
            ),
            const SizedBox(height: 12),
            for (final c in categories)
              panel(
                ListTile(
                  title: Text(c['name']),
                  subtitle: Text(
                    c['visible'] == 1 ? 'Visible en caja' : 'Oculta en caja',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Editar ${c['name']}',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => editCategory(c),
                      ),
                      IconButton(
                        tooltip: 'Eliminar ${c['name']}',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: busy ? null : () => removeCategory(c),
                      ),
                    ],
                  ),
                  onTap: () => editCategory(c),
                ),
              ),
          ] else if (adminSection == 'Ingredientes') ...[
            FilledButton.icon(
              onPressed: () => editIngredient(),
              icon: const Icon(Icons.add),
              label: const Text('Crear ingrediente'),
            ),
            for (final i in recipeIngredients)
              Card(
                child: ListTile(
                  title: Text(i['name']),
                  subtitle: Text(
                    addonOf(i['id'])?['enabled'] == 1
                        ? 'Receta y extra'
                        : 'Solo receta',
                  ),
                  trailing: IconButton(
                    tooltip: 'Eliminar ingrediente',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => deleteIngredient(i),
                  ),
                  onTap: () => editIngredient(i),
                ),
              ),
          ] else ...[
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Nuevo artículo de stock'),
              onPressed: busy ? null : createStockItem,
            ),
            for (final i in ingredients.where(
              (i) => addonOf(i['id'])?['kind'] == 'Crema',
            ))
              ListTile(
                title: Text(i['name']),
                subtitle: Text(
                  addonOf(i['id'])?['enabled'] == 1
                      ? 'Crema disponible'
                      : 'Crema agotada',
                ),
                onTap: () => editIngredient(i, 'Crema'),
              ),
            for (final i in ingredients.where(
              (i) => addonOf(i['id'])?['kind'] != 'Crema',
            ))
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      i['name'],
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      "${i['available']} ${i['unit']} disponibles · ${i['reserved']} reservadas",
                    ),
                    if (numOf(i['available']) <= numOf(i['minimum']))
                      pill('Stock bajo', color: ember),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () => replenish(i),
                          child: const Text('Reponer'),
                        ),
                        if (numOf(i['stock_only'] ?? 0) == 1)
                          TextButton(
                            onPressed: () => replenish(i, use: true),
                            child: const Text('Registrar uso'),
                          ),
                        if (numOf(i['stock_only'] ?? 0) == 1)
                          TextButton(
                            onPressed: busy ? null : () => confirmRemoval('removeStockItem', i,
                              "Se ocultará el artículo con su saldo de ${i['stock']} ${i['unit']}. Se conservarán sus movimientos."),
                            child: const Text('Retirar artículo'),
                          ),
                        TextButton(
                          onPressed: () => editMinimum(i),
                          child: const Text('Ajustar mínimo'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ],
      ],
    );
  }

  Widget sales() {
    final today = DateTime.parse(data!['today']);
    final date = selectedDay ?? today;
    final day = date.toIso8601String().substring(0, 10);
    final sold =
        orders
            .where(
              (o) =>
                  o['status'] == 'Entregado' &&
                  o['delivered_at'].toString().startsWith(day),
            )
            .toList();
    final closed =
        orders
            .where(
              (o) =>
                  o['status'] == 'Cancelado' &&
                  o['cancelled_at'].toString().startsWith(day),
            )
            .toList();
    final sum = sold.fold(0, (n, o) => n + numOf(o['total']));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: DateTime(2020),
                lastDate: today,
              );
              if (d != null) setState(() => selectedDay = d);
            },
            icon: const Icon(Icons.date_range),
            label: Text('${date.day}/${date.month}/${date.year}'),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: ink,
            borderRadius: BorderRadius.circular(16),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ventas entregadas',
                style: TextStyle(color: Colors.white70),
              ),
              Text(
                money(sum),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                '${sold.length} entregados   ·   ${closed.length} cancelados',
                style: const TextStyle(color: Colors.white),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (sold.isEmpty && closed.isEmpty)
          empty('Aún no hay pedidos cerrados para esta fecha.'),
        for (final o in [...sold, ...closed]) ticket(o, actions: false),
      ],
    );
  }

  Future<void> logout() async {
    try {
      await widget.api.call('logout', {});
    } catch (e) {
      toast(e.toString());
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 830;
    final count = cart.values.fold(0, (a, b) => a + b);
    final canStepBack =
        tab != allowed.first ||
        tab == 2 && adminSection != 'Inicio' ||
        tab == 0 && !draftPaused && (startingOrder || slots.isNotEmpty) ||
        tab == 1 && stage != 'Activos';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: canStepBack ? BackButton(onPressed: goBack) : null,
          backgroundColor: cream,
          title: const Row(
            children: [
              Icon(Icons.local_fire_department_rounded, color: ember),
              SizedBox(width: 8),
              Text(
                'Brasa Caja',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1,
                ),
              ),
            ],
          ),
          actions: [
            if (wide) Text(widget.name),
            IconButton(
              tooltip: 'Actualizar',
              onPressed: busy ? null : load,
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: 'Cerrar sesión',
              onPressed: busy ? null : logout,
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: SafeArea(
          child: Row(
            children: [
              if (wide && allowed.length > 1)
                NavigationRail(
                  extended: true,
                  selectedIndex: allowed.indexOf(tab),
                  onDestinationSelected:
                      (i) => setState(() => tab = allowed[i]),
                  destinations: [
                    for (final i in allowed)
                      NavigationRailDestination(
                        icon: Icon(tabIcons[i]),
                        label: Text(tabs[i]),
                      ),
                  ],
                ),
              Expanded(
                child: Column(
                  children: [
                    if (error.isNotEmpty)
                      Material(
                        color: const Color(0xffffdfce),
                        child: ListTile(
                          title: Text(error),
                          trailing: IconButton(
                            onPressed: load,
                            icon: const Icon(Icons.refresh),
                          ),
                        ),
                      ),
                    if (data != null &&
                        widget.role == 'caja' &&
                        readyOrders.isNotEmpty)
                      Material(
                        color: const Color(0xffdcead9),
                        child: ListTile(
                          leading: const Icon(Icons.takeout_dining_outlined),
                          title: Text(
                            'Listos para recojo (${readyOrders.length})',
                          ),
                          subtitle: Text(
                            readyOrders
                                .map((o) => "#${o['id']} · ${o['customer']}")
                                .join('   '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap:
                              () => setState(() {
                                tab = 1;
                                stage = 'Listo';
                              }),
                        ),
                      ),
                    if (busy) const LinearProgressIndicator(minHeight: 2),
                    Expanded(
                      child:
                          data == null
                              ? (error.isEmpty
                                  ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                  : const SizedBox())
                              : RefreshIndicator(
                                onRefresh: load,
                                child: ListView(
                                  key: PageStorageKey<String>(
                                    'workspace-$tab-${tab == 2 ? adminSection : ''}',
                                  ),
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    16,
                                    22,
                                  ),
                                  children: [
                                    title(
                                      tab == 2 && adminSection != 'Inicio'
                                          ? (adminSection == 'Carta'
                                              ? 'Productos de la carta'
                                              : adminSection == 'Extras'
                                              ? 'Precios de extras'
                                              : adminSection)
                                          : headings[tab],
                                    ),
                                    const SizedBox(height: 14),
                                    switch (tab) {
                                      0 => register(),
                                      1 => kitchen(),
                                      2 => inventory(),
                                      _ => sales(),
                                    },
                                  ],
                                ),
                              ),
                    ),
                    if (tab == 0 &&
                        !draftPaused &&
                        slots.isNotEmpty &&
                        data != null)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                        child: FilledButton.icon(
                          onPressed:
                              cart.length != slots.length ||
                                      activeSlot >= 0 ||
                                      busy
                                  ? null
                                  : checkout,
                          icon: const Icon(Icons.shopping_bag_outlined),
                          label: Text(
                            'Ver comanda ($count)    ·    ${money(total)}',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar:
            wide || allowed.length < 2
                ? null
                : NavigationBar(
                  selectedIndex: allowed.indexOf(tab),
                  onDestinationSelected:
                      (i) => setState(() => tab = allowed[i]),
                  destinations: [
                    for (final i in allowed)
                      NavigationDestination(
                        icon: Icon(tabIcons[i]),
                        label: tabs[i],
                      ),
                  ],
                ),
      ),
    );
  }
}
