// Prompt injection cards: the sections DSH Go writes into the local engine's
// AGENTS.md. Android only; the other hosts keep their built-in instructions.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../runtime/prompt_injections.dart';
import '../../state/android_features.dart';
import '../../state/hosts_state.dart';
import '../common/list_page_row.dart';
import '../phone/phone_control_screen.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

class PromptInjectionsPage extends ConsumerWidget {
  const PromptInjectionsPage({super.key});

  static const _order = ['environment', 'dsh-ui', 'phone', 'diagnostics'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final android = ref.watch(operatingSystemProvider) == 'android';
    final local = ref.watch(activeHostProvider).isLocal;
    final canEdit = android && local;
    final async = canEdit ? ref.watch(promptInjectionsProvider) : null;
    return AppPage.list(
      title: l10n.promptInjectionsTitle,
      subtitle: Text(l10n.promptInjectionsSummary),
      children: [
        if (!android || !local)
          SettingsSection(
            children: [
              ListPageRow(
                icon: AppIcons.settings,
                title: l10n.promptInjectionsTitle,
                subtitle: android ? l10n.promptInjectionsLocalOnly : l10n.promptInjectionsAndroidOnly,
                subtitleMaxLines: 4,
              ),
            ],
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              l10n.promptInjectionsIntro,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
          async!.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => SettingsSection(
              children: [
                ListPageRow(
                  icon: AppIcons.settings,
                  title: l10n.promptSectionFailed,
                  onTap: () => unawaited(ref.read(promptInjectionsProvider.notifier).refresh()),
                  trailing: IconButton(
                    icon: const Icon(Icons.refresh, size: 20),
                    onPressed: () => unawaited(ref.read(promptInjectionsProvider.notifier).refresh()),
                  ),
                ),
              ],
            ),
            data: (data) => SettingsSection(
              children: [
                for (final id in _order)
                  if (data.byId(id) case final section?) _SectionCard(section: section),
                ListPageRow(
                  icon: AppIcons.operate,
                  title: l10n.promptSectionTools,
                  subtitle: l10n.promptSectionToolsSummary,
                  value: l10n.promptSectionToolsValue,
                  onTap: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PhoneControlScreen())),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SectionCard extends ConsumerWidget {
  const _SectionCard({required this.section});

  final PromptSection section;

  String _title(L10n l10n) => switch (section.id) {
    'environment' => l10n.promptSectionEnvironment,
    'dsh-ui' => l10n.promptSectionDshUi,
    'phone' => l10n.promptSectionPhone,
    _ => l10n.promptSectionDiagnostics,
  };

  IconData get _icon => switch (section.id) {
    'environment' => AppIcons.engine,
    'dsh-ui' => AppIcons.chat,
    'phone' => AppIcons.phoneControl,
    _ => AppIcons.diagnostics,
  };

  String _status(L10n l10n) {
    if (!section.available) {
      return section.id == 'phone' ? l10n.promptSectionPhoneOff : l10n.promptSectionVisualOff;
    }
    if (!section.enabled) return l10n.promptSectionDisabled;
    return section.modified ? l10n.promptSectionModified : l10n.promptSectionDefault;
  }

  Future<void> _set(BuildContext context, WidgetRef ref, bool enabled) async {
    try {
      await ref.read(promptInjectionsProvider.notifier).setSection(section.id, enabled: enabled, text: section.text);
    } catch (_) {
      if (context.mounted) _toast(context, context.l10n.promptSectionFailed);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return ListPageRow(
      icon: _icon,
      title: _title(l10n),
      subtitle: _status(l10n),
      subtitleMaxLines: 2,
      trailing: Switch(
        key: ValueKey('prompt-section-${section.id}'),
        value: section.enabled,
        onChanged: section.available ? (value) => unawaited(_set(context, ref, value)) : null,
      ),
      onTap: section.available
          ? () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => PromptSectionEditPage(section: section)))
          : null,
    );
  }
}

class PromptSectionEditPage extends ConsumerStatefulWidget {
  const PromptSectionEditPage({super.key, required this.section});

  final PromptSection section;

  @override
  ConsumerState<PromptSectionEditPage> createState() => _PromptSectionEditPageState();
}

class _PromptSectionEditPageState extends ConsumerState<PromptSectionEditPage> {
  static const _limit = 64 * 1024;

  late final TextEditingController _text = TextEditingController(
    text: widget.section.text ?? widget.section.defaultText,
  );
  bool _saving = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String _title(L10n l10n) => switch (widget.section.id) {
    'environment' => l10n.promptSectionEnvironment,
    'dsh-ui' => l10n.promptSectionDshUi,
    'phone' => l10n.promptSectionPhone,
    _ => l10n.promptSectionDiagnostics,
  };

  Future<void> _save({String? text}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(promptInjectionsProvider.notifier)
          .setSection(widget.section.id, enabled: widget.section.enabled, text: text);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        _toast(context, context.l10n.promptSectionFailed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final value = _text.text;
    final tooLong = value.length > _limit;
    return AppPage.list(
      title: _title(l10n),
      subtitle: Text(l10n.promptSectionEditHint),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _text,
            minLines: 16,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
            decoration: InputDecoration(
              hintText: l10n.promptSectionDefaultText,
              errorText: tooLong ? l10n.promptSectionTooLong : null,
              counterText: '${value.length} / $_limit',
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Row(
            children: [
              TextButton(
                onPressed: _saving ? null : () => unawaited(_save(text: null)),
                child: Text(l10n.promptSectionReset),
              ),
              const Spacer(),
              FilledButton(
                onPressed: _saving || tooLong
                    ? null
                    : () => unawaited(
                        _save(
                          text: value.trim().isEmpty || value.trim() == widget.section.defaultText.trim()
                              ? null
                              : value,
                        ),
                      ),
                child: Text(l10n.promptSectionSave),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Text(
            l10n.promptSectionRestart,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: DshColors.of(context).textTertiary),
          ),
        ),
      ],
    );
  }
}

void _toast(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));
}
