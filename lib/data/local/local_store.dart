import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models.dart';
import '../../core/repositories.dart';

enum LocalSection { house, pantry, list, purchases, movements }

/// All local data, in memory and mirrored to a single shared_preferences key.
/// One key means closing a purchase is saved whole or not at all.
class LocalStore {
  LocalStore._(this._prefs);

  static const storageKey = 'vamos_as_compras.house.v1';
  static const corruptedKey = '$storageKey.corrompido';

  final SharedPreferences _prefs;
  final _changes = StreamController<Set<LocalSection>>.broadcast(sync: true);
  final _saving = StreamController<bool>.broadcast(sync: true);
  final _errors = StreamController<AppFailure>.broadcast();

  String houseName = 'Nossa casa';
  String houseCity = 'Curitiba';
  final Map<String, PantryItem> pantry = {};
  final Map<String, ListItem> list = {};
  final Map<String, Purchase> purchases = {};
  final Map<String, Movement> movements = {};

  AppFailure? _openingFailure;
  bool _dirty = false;
  Future<void>? _writer;

  bool get isSaving => _writer != null;
  Stream<bool> get saving => _saving.stream;

  /// Problems found while opening wait for the first listener.
  Stream<AppFailure> get errors => Stream.multi((out) {
        if (_openingFailure case final failure?) {
          _openingFailure = null;
          out.add(failure);
        }
        final sub = _errors.stream.listen(out.add);
        out.onCancel = sub.cancel;
      });

  static Future<LocalStore> open() async {
    final prefs = await SharedPreferences.getInstance();
    final store = LocalStore._(prefs);
    final raw = prefs.getString(storageKey);
    if (raw == null) return store;
    var damaged = 0;
    try {
      damaged = store._load(Map<String, Object?>.from(jsonDecode(raw) as Map));
    } catch (_) {
      damaged = -1;
    }
    if (damaged != 0) {
      // Unreadable data is set aside, never silently overwritten.
      await prefs.setString(corruptedKey, raw);
      store._openingFailure = AppFailure(switch (damaged) {
        -1 => 'Os dados salvos neste aparelho estavam danificados e não '
            'puderam ser abertos. Uma cópia deles foi guardada.',
        1 => 'Um registro salvo neste aparelho estava danificado e foi '
            'ignorado. O restante está aqui.',
        _ => '$damaged registros salvos neste aparelho estavam danificados e '
            'foram ignorados. O restante está aqui.',
      });
    }
    return store;
  }

  /// Loads what is readable and returns how many records were not.
  int _load(Map<String, Object?> json) {
    var damaged = 0;
    void section<T>(
      String key,
      Map<String, T> into,
      T Function(String id, Map<String, Object?> m) parse,
    ) {
      final docs = json[key];
      if (docs is! Map) {
        if (docs != null) damaged++;
        return;
      }
      docs.forEach((id, m) {
        try {
          into[id as String] = parse(id, Map<String, Object?>.from(m as Map));
        } catch (_) {
          damaged++;
        }
      });
    }

    section('pantry', pantry, PantryItem.fromMap);
    section('list', list, ListItem.fromMap);
    section('purchases', purchases, Purchase.fromMap);
    section('movements', movements, Movement.fromMap);
    if (json['houseName'] case final String name) houseName = name;
    if (json['houseCity'] case final String city) houseCity = city;
    return damaged;
  }

  String _encode() => jsonEncode({
        'houseName': houseName,
        'houseCity': houseCity,
        'pantry': pantry.map((k, v) => MapEntry(k, v.toMap())),
        'list': list.map((k, v) => MapEntry(k, v.toMap())),
        'purchases': purchases.map((k, v) => MapEntry(k, v.toMap())),
        'movements': movements.map((k, v) => MapEntry(k, v.toMap())),
      });

  /// Runs [change] in memory, tells listeners at once and schedules the save.
  void mutate(Set<LocalSection> sections, void Function() change) {
    change();
    _changes.add(sections);
    _dirty = true;
    if (_writer == null) {
      _writer = _drain();
      _saving.add(true);
    }
  }

  /// One write at a time, always with the latest state: an older snapshot can
  /// never land on top of a newer one.
  Future<void> _drain() async {
    // Changes made in the same event loop turn share one write.
    await Future<void>.value();
    while (_dirty) {
      _dirty = false;
      var saved = false;
      try {
        saved = await _prefs.setString(storageKey, _encode());
      } catch (_) {
        // Reported below.
      }
      if (!saved) {
        _errors.add(AppFailure(
          'Não foi possível salvar neste aparelho. Verifique se há espaço '
          'livre; a próxima alteração tenta salvar tudo de novo.',
        ));
      }
    }
    _writer = null;
    _saving.add(false);
  }

  void report(AppFailure failure) => _errors.add(failure);

  /// Completes when everything changed so far has been written.
  Future<void> flush() => _writer ?? Future<void>.value();

  /// Emits the current value, then again whenever [section] changes.
  Stream<T> watch<T>(LocalSection section, T Function() read) =>
      Stream.multi((out) {
        out.add(read());
        final sub = _changes.stream
            .where((changed) => changed.contains(section))
            .listen((_) => out.add(read()));
        out.onCancel = sub.cancel;
      });
}
