import 'package:flutter/material.dart';

class FormFeedback {
  final _keys = <String, GlobalKey>{};
  String? _field, _message;

  GlobalKey anchor(String field) => _keys.putIfAbsent(field, () => GlobalKey());
  String? error(String field) => field == _field ? _message : null;

  bool check(StateSetter rebuild, Map<String, String?> errors) {
    final invalid = errors.entries.where((e) => e.value != null).firstOrNull;
    if (invalid == null) {
      if (_field != null) {
        rebuild(() {
          _field = null;
          _message = null;
        });
      }
      return true;
    }
    rebuild(() {
      _field = invalid.key;
      _message = invalid.value;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _keys[invalid.key]?.currentContext;
      if (context != null) {
        Scrollable.ensureVisible(
          context,
          alignment: .35,
          duration: const Duration(milliseconds: 250),
        );
      }
    });
    return false;
  }

  Widget entry(String label, String value, ValueChanged<String> update) =>
      TextFormField(
        key: anchor(label),
        initialValue: value,
        decoration: InputDecoration(labelText: label, errorText: error(label)),
        onChanged: update,
      );
}
