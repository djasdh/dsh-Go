// The App's managed AGENTS.md sections, as editable cards (Android only).
//
// The native side owns the defaults and the generated file; this controller
// only asks for the current sections and sends one section's override back.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class PromptSection {
  const PromptSection({
    required this.id,
    required this.defaultText,
    required this.enabled,
    required this.available,
    this.text,
  });

  final String id;
  final String defaultText;
  final bool enabled;

  /// False when the current feature switch means this section is not injected.
  final bool available;

  /// The person's replacement; null keeps [defaultText].
  final String? text;

  bool get modified => text != null;
  String get effectiveText => text ?? defaultText;

  factory PromptSection.fromMap(Map<Object?, Object?> map) => PromptSection(
    id: map['id'] as String? ?? '',
    defaultText: map['defaultText'] as String? ?? '',
    enabled: map['enabled'] != false,
    available: map['available'] != false,
    text: (map['text'] as String?)?.trim().isEmpty == true ? null : map['text'] as String?,
  );
}

class PromptInjections {
  const PromptInjections({required this.installed, required this.sections});

  /// Whether the local runtime is installed; the cards work regardless, but
  /// the write only lands in AGENTS.md once it is.
  final bool installed;
  final List<PromptSection> sections;

  PromptSection? byId(String id) {
    for (final section in sections) {
      if (section.id == id) return section;
    }
    return null;
  }
}

class PromptInjectionsController extends AsyncNotifier<PromptInjections> {
  static const _channel = MethodChannel('dsh/runtime');

  @override
  Future<PromptInjections> build() => _read();

  Future<PromptInjections> _read() async {
    final raw = await _channel.invokeMethod<Object?>('promptSections');
    return _parse(raw);
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(_read);
  }

  Future<void> setSection(String id, {required bool enabled, String? text}) async {
    final raw = await _channel.invokeMethod<Object?>('setPromptSection', {'id': id, 'enabled': enabled, 'text': text});
    state = AsyncData(_parse(raw));
  }

  static PromptInjections _parse(Object? raw) {
    final map = raw is Map ? raw : const {};
    final sections = <PromptSection>[];
    final list = map['sections'];
    if (list is List) {
      for (final entry in list) {
        if (entry is Map) sections.add(PromptSection.fromMap(entry.cast<Object?, Object?>()));
      }
    }
    return PromptInjections(installed: map['installed'] == true, sections: sections);
  }
}

final promptInjectionsProvider = AsyncNotifierProvider<PromptInjectionsController, PromptInjections>(
  PromptInjectionsController.new,
);
