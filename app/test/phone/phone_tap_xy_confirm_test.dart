import 'dart:ui' show SemanticsAction;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/phone_state.dart';
import 'package:dsh_app/ui/phone/phone_control_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'harness.dart';
import 'support.dart';

Future<void> settlePolicies() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

FakePhoneNative tapXyNative() => FakePhoneNative(
  policies: {
    ...defaultPolicies(),
    'localOcrEnabled': false,
    'tapXyConfirm': false,
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'only Boolean tap-xy values are known and ordinary writes omit the flag',
    () {
      expect(const PhonePolicies().tapXyConfirm, isNull);
      expect(PhonePolicies.fromMap({}).tapXyConfirm, isNull);
      for (final value in <Object?>[null, 0, 1, 'true', 'false', {}, []]) {
        expect(
          PhonePolicies.fromMap({'tapXyConfirm': value}).tapXyConfirm,
          isNull,
        );
      }
      for (final enabled in [true, false]) {
        final policies = PhonePolicies.fromMap({'tapXyConfirm': enabled});
        expect(policies.tapXyConfirm, enabled);
        for (final copy in [
          policies.withConfirmMode(PhoneConfirmMode.task),
          policies.withUnlock(PhoneUnlock.ownApp, true),
          policies.withRule('example.app', AppRule.deny),
          policies.withAlwaysAllow(enabled: true, packages: ['allowed.app']),
          policies.withLocalOcrEnabled(false),
          policies.withAutoDismissEnabled(false),
        ]) {
          expect(copy.tapXyConfirm, enabled);
          expect(copy.toWire().containsKey('tapXyConfirm'), isFalse);
        }
        expect(policies.toWire().containsKey('tapXyConfirm'), isFalse);
        expect(policies.withTapXyConfirm(null).tapXyConfirm, isNull);
      }
    },
  );

  test('changing the tap-xy mirror preserves every other policy field', () {
    const policies = PhonePolicies(
      denyPackages: ['denied.app'],
      confirmEveryWritePackages: ['confirmed.app'],
      alwaysAllowEnabled: true,
      alwaysAllowPackages: ['allowed.app'],
      labels: {'allowed.app': 'Allowed'},
      defaultDeny: ['default.denied'],
      defaultConfirm: ['default.confirmed'],
      confirmMode: PhoneConfirmMode.task,
      unlocks: {PhoneUnlock.ownApp},
      localOcrEnabled: false,
      autoDismissEnabled: true,
      tapXyConfirm: true,
    );
    final copy = policies.withTapXyConfirm(false);
    expect(copy.tapXyConfirm, isFalse);
    expect(copy.toWire(), policies.toWire());
    expect(copy.labels, policies.labels);
    expect(copy.defaultDeny, policies.defaultDeny);
    expect(copy.defaultConfirm, policies.defaultConfirm);
    expect(copy.unlocks, policies.unlocks);
    expect(copy.localOcrEnabled, isFalse);
    expect(copy.autoDismissEnabled, isTrue);
  });

  for (final enabled in [false, true]) {
    test('channel sends only the tap-xy field when writing $enabled', () async {
      final native = tapXyNative()..install();
      expect(await PhoneChannel().setTapXyConfirmEnabled(enabled), isTrue);
      expect(native.methods, ['setPolicies']);
      expect(native.calls.single.arguments, {'tapXyConfirm': enabled});
    });
  }

  for (final accepted in [true, false]) {
    for (final readable in [true, false]) {
      test(
        'write $accepted and readback $readable retain separate tap-xy facts',
        () async {
          final native = tapXyNative();
          native.install();
          final container = ProviderContainer();
          addTearDown(container.dispose);
          container.read(phoneProvider);
          await settlePolicies();
          native.calls.clear();
          native.onSetPolicies = (args) async {
            expect(args, {'tapXyConfirm': true});
            return accepted;
          };
          native.onGetPolicies = () async =>
              readable ? {...defaultPolicies(), 'tapXyConfirm': true} : null;
          final result = await container
              .read(phoneProvider.notifier)
              .setTapXyConfirmEnabled(true);
          expect(result, accepted);
          final policies = container.read(phoneProvider).policies!;
          expect(policies.tapXyConfirm, readable ? isTrue : isNull);
          expect(policies.localOcrEnabled, isFalse);
          expect(native.methods, ['setPolicies', 'getPolicies']);
        },
      );
    }
  }

  testWidgets('the switch writes only tap-xy and falls back to a labelled retry', (
    tester,
  ) async {
    final native = tapXyNative();
    await pumpPhone(
      tester,
      ProviderScope(
        overrides: [operatingSystemProvider.overrideWithValue('android')],
        child: const PhoneControlScreen(),
      ),
      native: native,
    );
    await openPhoneFold(tester, 'phone-more-options');
    final toggle = find.byKey(const ValueKey('phone-tap-xy-switch'));
    await tester.ensureVisible(toggle);
    expect(tester.widget<Switch>(toggle).value, isFalse);
    native.calls.clear();
    native.onSetPolicies = (args) async {
      expect(args, {'tapXyConfirm': true});
      return true;
    };
    native.onGetPolicies = () async => {
      ...defaultPolicies(),
      'tapXyConfirm': true,
    };
    await tester.tap(toggle);
    await settlePhone(tester);
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(native.methods, ['setPolicies', 'getPolicies']);

    native.calls.clear();
    native.onSetPolicies = (args) async {
      expect(args, {'tapXyConfirm': false});
      return true;
    };
    native.onGetPolicies = () async => null;
    await tester.tap(toggle);
    await settlePhone(tester);
    final retry = find.byKey(const ValueKey('phone-tap-xy-retry'));
    expect(toggle, findsNothing);
    expect(retry, findsOneWidget);
    expect(native.methods, ['setPolicies', 'getPolicies']);
    final merged = find
        .ancestor(of: retry, matching: find.byType(MergeSemantics))
        .first;
    final semantics = tester.getSemantics(merged).getSemanticsData();
    expect(semantics.label, contains(appL10n.phoneTapXyConfirmTitle));
    expect(semantics.label, contains(appL10n.phoneCheckUnknown));
    expect(semantics.label, contains(appL10n.commonRetry));
    expect(semantics.hasAction(SemanticsAction.tap), isTrue);

    native.calls.clear();
    native.onGetPolicies = () async => {
      ...defaultPolicies(),
      'tapXyConfirm': false,
    };
    await tester.tap(retry);
    await settlePhone(tester);
    expect(retry, findsNothing);
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(native.methods, ['getPolicies']);
  });
}
