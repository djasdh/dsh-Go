import 'dart:convert';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which fast-lane loop drives the phone. `mobileAgent` is the Mobile-Agent
/// v3.5 vision loop (one screenshot, one tool call); `standard` is the older
/// text-screen planner.
enum PhoneOperatorEngine { standard, mobileAgent }

final phoneOperatorEngineProvider = AsyncNotifierProvider<PhoneOperatorEnginePreference, PhoneOperatorEngine>(
  PhoneOperatorEnginePreference.new,
);

class PhoneOperatorEnginePreference extends AsyncNotifier<PhoneOperatorEngine> {
  static const _key = 'phone_operator_engine';

  @override
  Future<PhoneOperatorEngine> build() async {
    final stored = (await SharedPreferences.getInstance()).getString(_key);
    for (final engine in PhoneOperatorEngine.values) {
      if (engine.name == stored) return engine;
    }
    return PhoneOperatorEngine.mobileAgent;
  }

  Future<void> select(PhoneOperatorEngine engine) async {
    final previous = await future;
    state = AsyncData(engine);
    var saved = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      saved = await prefs.setString(_key, engine.name);
    } finally {
      if (!saved && ref.mounted) state = AsyncData(previous);
    }
    if (!saved) throw StateError('phone operator engine was not saved');
  }
}

/// Null leaves phone control to the main model. Only route/model names are stored;
/// requests always resolve their credentials from the existing key stores.
final phoneOperatorModelPreferenceProvider = AsyncNotifierProvider<PhoneOperatorModelPreference, ModelSelection?>(
  PhoneOperatorModelPreference.new,
);

class PhoneOperatorModelPreference extends AsyncNotifier<ModelSelection?> {
  static const _key = 'phone_operator_model';

  @override
  Future<ModelSelection?> build() async {
    final stored = (await SharedPreferences.getInstance()).getString(_key);
    if (stored == null) return null;
    try {
      return ModelSelection.fromJson(jsonDecode(stored));
    } on FormatException {
      return null;
    }
  }

  var _latest = 0;

  Future<void> select(ModelSelection? model) async {
    final previous = await future;
    // The fast path never changes the main conversation's thinking preference.
    final next = model == null ? null : ModelSelection(provider: model.provider, model: model.model);
    // Shown at once, so a second pick made while this one is saving compares against it.
    final pick = ++_latest;
    if (ref.mounted) state = AsyncData(next);
    var saved = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      saved = next == null ? await prefs.remove(_key) : await prefs.setString(_key, jsonEncode(next.toJson()));
    } finally {
      // A failed write, returned or thrown, rolls back only if no later pick replaced it.
      if (!saved && pick == _latest && ref.mounted) state = AsyncData(previous);
    }
    if (!saved) throw StateError('phone operator preference was not saved');
  }
}
