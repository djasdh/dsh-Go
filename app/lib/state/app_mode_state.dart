// 模式: 工作 (the DSH chat, in either 界面) is the only mode with an entry.
// 伙伴 (the companion room) and 酒馆 (role play) still exist in code but no
// longer have a visible entry or a startup preference.
//
// Not to be confused with 界面 (ui_mode_state.dart), which picks how 工作 is
// drawn.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppMode { work, companion, tavern }

class AppModeState {
  const AppModeState({this.startup = AppMode.work, this.loaded = true});

  /// The mode a launch opens in. Always [AppMode.work]: the other modes have
  /// no visible entry, and an old stored value must not open one on launch.
  final AppMode startup;
  final bool loaded;
}

class AppModeController extends Notifier<AppModeState> {
  static const key = 'app_mode.startup';

  @override
  AppModeState build() => const AppModeState();

  Future<void> setStartup(AppMode mode) async {
    state = AppModeState(startup: mode, loaded: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, mode.name);
    } catch (_) {}
  }
}

final appModeProvider = NotifierProvider<AppModeController, AppModeState>(AppModeController.new);
