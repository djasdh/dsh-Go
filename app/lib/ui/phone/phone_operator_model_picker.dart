import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../phone/operator/phone_operator_session_model.dart';
import '../../state/hosts_state.dart';
import '../../state/phone_operator_settings.dart';
import '../../state/read_list_identity.dart';
import '../common/app_sheet.dart';
import '../common/list_page_row.dart';
import '../onboarding/api_key_page.dart';
import '../providers/providers_page.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

final _localModels = FutureProvider.autoDispose<List<ModelInfo>>(listPhoneOperatorModels);

class PhoneOperatorModelPicker extends ConsumerWidget {
  const PhoneOperatorModelPicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final preference = ref.watch(phoneOperatorModelPreferenceProvider);
    final selected = preference.value;
    return ListPageRow(
      icon: AppIcons.model,
      title: l10n.phoneOperatorModelTitle,
      subtitle: selected?.model ?? l10n.phoneOperatorModelOff,
      onTap: preference.isLoading ? null : () => _pick(context, ref, selected),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref, ModelSelection? current) async {
    final picked = await showAppSheet<({ModelSelection? model})>(
      context,
      builder: (sheet) => Consumer(
        builder: (context, ref, _) {
          final l10n = context.l10n;
          final models = ref.watch(_localModels);
          Widget option(String title, ModelSelection? model, {String? subtitle}) {
            final selected = current?.provider == model?.provider && current?.model == model?.model;
            return ListPageRow(
              title: title,
              subtitle: subtitle ?? model?.provider,
              chevron: false,
              trailing: selected ? const Icon(AppIcons.selected) : null,
              onTap: () => Navigator.pop(sheet, (model: model)),
            );
          }

          return SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SheetHeader(l10n.phoneOperatorModelTitle),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Text(
                    l10n.phoneOperatorModelHint,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: DshColors.of(context).textTertiary, height: 1.5),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      option(l10n.phoneOperatorModelOff, null, subtitle: l10n.phoneOperatorModelOffDetail),
                      ...models.when(
                        loading: () => const [Center(child: CircularProgressIndicator())],
                        error: (_, _) => [
                          ListPageRow(title: l10n.viewModelLoadFailed, onTap: () => ref.invalidate(_localModels)),
                        ],
                        data: (items) => [
                          if (items.isEmpty) ...[
                            ListPageRow(
                              title: l10n.viewModelNone,
                              subtitle: l10n.viewModelEnterKey,
                              onTap: () async {
                                await Navigator.of(context)
                                    .push(MaterialPageRoute<void>(builder: (_) => const ApiKeyPage(onboarding: false)));
                                if (context.mounted) ref.invalidate(_localModels);
                              },
                            ),
                            if (ref.watch(activeHostProvider).isLocal)
                              ListPageRow(
                                title: l10n.viewModelManageProviders,
                                subtitle: l10n.commonThisPhone,
                                onTap: ref.watch(readListLiveConnectionProvider)?.isLocal == true
                                    ? () async {
                                        if (!ref.read(activeHostProvider).isLocal ||
                                            ref.read(readListLiveConnectionProvider)?.isLocal != true) {
                                          return;
                                        }
                                        await Navigator.of(context)
                                            .push(MaterialPageRoute<void>(builder: (_) => const ProvidersPage()));
                                        if (context.mounted) ref.invalidate(_localModels);
                                      }
                                    : null,
                              )
                            else
                              ListPageRow(
                                title: l10n.remoteSwitchToPhone,
                                subtitle: l10n.viewModelManageProviders,
                                onTap: () => ref.read(activeHostProvider.notifier).select(HostRef.local),
                              ),
                          ],
                          for (final item in items)
                            option(item.name, ModelSelection(provider: item.provider, model: item.id)),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (picked == null || !context.mounted) return;
    if (picked.model?.provider == current?.provider && picked.model?.model == current?.model) return;
    try {
      await ref.read(phoneOperatorModelPreferenceProvider.notifier).select(picked.model);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.phoneActionFailedLater)));
      }
    }
  }
}

class PhoneOperatorEnginePicker extends ConsumerWidget {
  const PhoneOperatorEnginePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final engine = ref.watch(phoneOperatorEngineProvider).value ?? PhoneOperatorEngine.mobileAgent;
    return ListPageRow(
      icon: AppIcons.operate,
      title: l10n.phoneOperatorEngineTitle,
      subtitle: engine == PhoneOperatorEngine.mobileAgent
          ? l10n.phoneOperatorEngineMobileAgent
          : l10n.phoneOperatorEngineStandard,
      onTap: () => _pick(context, ref, engine),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref, PhoneOperatorEngine current) async {
    final picked = await showAppSheet<PhoneOperatorEngine>(
      context,
      builder: (sheet) => Consumer(
        builder: (context, ref, _) {
          final l10n = context.l10n;
          Widget option(PhoneOperatorEngine engine, String title) => ListPageRow(
            title: title,
            subtitle: engine == PhoneOperatorEngine.mobileAgent
                ? l10n.phoneOperatorEngineHint
                : l10n.phoneOperatorEngineStandard,
            chevron: false,
            trailing: current == engine ? const Icon(AppIcons.selected) : null,
            onTap: () => Navigator.pop(sheet, engine),
          );
          return SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SheetHeader(l10n.phoneOperatorEngineTitle),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      option(PhoneOperatorEngine.mobileAgent, l10n.phoneOperatorEngineMobileAgent),
                      option(PhoneOperatorEngine.standard, l10n.phoneOperatorEngineStandard),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (picked == null || picked == current || !context.mounted) return;
    try {
      await ref.read(phoneOperatorEngineProvider.notifier).select(picked);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.phoneActionFailedLater)));
      }
    }
  }
}
