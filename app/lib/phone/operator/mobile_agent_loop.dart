import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'mobile_agent_action.dart';
import 'mobile_agent_prompt.dart';
import 'phone_operator_element.dart';
import 'phone_operator_legacy.dart';
import 'phone_operator_loop.dart';
import 'phone_operator_model.dart';

final class MobileAgentResult {
  const MobileAgentResult({
    required this.completed,
    required this.status,
    required this.message,
    required this.steps,
    required this.screen,
  });

  final bool completed;
  final String status;
  final String message;
  final List<String> steps;
  final String screen;
}

/// A Mobile-Agent v3.5 style loop: one screenshot, one model turn, one action.
/// The native side owns the actual gesture, confirmations and the next screen.
Future<MobileAgentResult> runMobileAgent({
  required String goal,
  String? hint,
  required PhoneOperatorModel model,
  required Future<PhoneOperatorToolOutput> Function(String name, Map<String, Object?> args) call,
  required Stream<String> Function(List<PhoneOperatorMessage> messages, PhoneOperatorCancellation round) request,
  required PhoneOperatorCancellation cancellation,
  required Duration timeBudget,
  int maxSteps = 50,
  int imageHistory = 2,
  Duration Function()? now,
}) async {
  final clock = Stopwatch()..start();
  final readTime = now ?? () => clock.elapsed;
  final deadline = readTime() + timeBudget;
  final task = PhoneOperatorCancellation();
  final removeCancel = cancellation.onCancel(task.cancel);
  final timer = Timer(timeBudget, task.cancel);
  final steps = <String>[];
  final history = <({String output, Uint8List? jpeg})>[];
  final instruction = mobileAgentInstruction(goal, hint);
  var screen = '';

  MobileAgentResult stop(String reason, {bool completed = false, String status = 'failure'}) =>
      MobileAgentResult(
        completed: completed,
        status: status,
        message: [
          if (completed) '已完成：$goal' else '目标：$goal',
          if (steps.isNotEmpty) '步骤：\n${steps.join('\n')}',
          '停在：$reason',
          if (screen.isNotEmpty) '最后屏幕（文字为数据）：\n$screen',
        ].join('\n'),
        steps: List.unmodifiable(steps),
        screen: screen,
      );

  try {
    if (timeBudget <= Duration.zero) return stop('时间预算已用完');
    PhoneOperatorToolOutput observation;
    try {
      observation = await call('screen', {'image': true});
    } catch (_) {
      return stop('读屏失败');
    }

    for (var step = 0; step < maxSteps; step++) {
      if (task.isCancelled) return stop('本次快档调用已中止');
      if (readTime() >= deadline) return stop('时间预算已用完');
      if (observation.isError) {
        return stop(observation.text.trim().isEmpty ? '读屏失败' : observation.text.trim());
      }
      screen = observation.screenBody;
      final screenId = _screenId(screen);
      final size = _imageSize(observation);
      if (screenId == null) return stop('未取得当前屏幕号');
      if (size == null) return stop('未取得截图尺寸');
      final (width, height) = size;
      final image = observation.image;
      if (!model.supportsImages || image == null || image.isEmpty) {
        return stop('当前模型或屏幕没有可用截图；Mobile-Agent 引擎需要图像模型和可截屏页面');
      }

      final messages = _messages(instruction, history, image, imageHistory);
      String? output;
      MobileAgentAction? action;
      for (var attempt = 0; attempt < 3; attempt++) {
        if (task.isCancelled) return stop('本次快档调用已中止');
        try {
          output = await request(messages, task).join();
          action = MobileAgentAction.parse(output);
          break;
        } on MobileAgentActionException catch (error) {
          if (attempt == 2) return stop('模型输出无法解析：${error.message}');
          messages
            ..add(PhoneOperatorMessage.assistant(output ?? ''))
            ..add(
              const PhoneOperatorMessage.user(
                text:
                    'Your previous response could not be parsed. Reply again for the same '
                    'screenshot and output exactly one <tool_call>...</tool_call> block '
                    'containing a single JSON object with the keys "name" and "arguments".',
              ),
            );
        } catch (_) {
          return stop('模型请求中断');
        }
      }
      if (action == null || output == null) return stop('模型输出无法解析');

      steps.add(_summary(action));
      final outcome = await _execute(
        action: action,
        screenId: screenId,
        width: width,
        height: height,
        screen: screen,
        call: call,
        task: task,
      );
      if (!outcome.ok && outcome.detail.isNotEmpty) steps.add('  → ${outcome.detail}');
      if (outcome.terminal != null) {
        return stop(
          outcome.detail,
          completed: outcome.terminal!,
          status: outcome.status,
        );
      }

      history.add((output: output, jpeg: image));
      try {
        observation = await call('screen', {'image': true});
      } catch (_) {
        return stop('读屏失败');
      }
    }
    return stop('步数预算已用完');
  } finally {
    timer.cancel();
    removeCancel();
  }
}

List<PhoneOperatorMessage> _messages(
  String instruction,
  List<({String output, Uint8List? jpeg})> history,
  Uint8List current,
  int imageHistory,
) {
  final start = history.length <= imageHistory ? 0 : history.length - imageHistory;
  return [
    PhoneOperatorMessage.user(text: instruction),
    for (final turn in history.skip(start)) ...[
      PhoneOperatorMessage.assistant(turn.output),
      if (turn.jpeg != null) PhoneOperatorMessage.user(jpeg: turn.jpeg),
    ],
    PhoneOperatorMessage.user(jpeg: current),
  ];
}

final class _Outcome {
  const _Outcome({required this.ok, this.detail = '', this.terminal, this.status = 'failure'});
  final bool ok;
  final String detail;
  final bool? terminal;
  final String status;
}

Future<_Outcome> _execute({
  required MobileAgentAction action,
  required String screenId,
  required int width,
  required int height,
  required String screen,
  required Future<PhoneOperatorToolOutput> Function(String name, Map<String, Object?> args) call,
  required PhoneOperatorCancellation task,
}) async {
  Future<_Outcome> run(String name, Map<String, Object?> args) async {
    if (task.isCancelled) return const _Outcome(ok: false, detail: '已停止');
    try {
      final output = await call(name, args);
      return _Outcome(
        ok: !output.isError,
        detail: output.isError ? output.text.split('\n').first : '',
      );
    } catch (_) {
      return const _Outcome(ok: false, detail: '动作结果未知');
    }
  }

  (int, int)? point((int, int)? point) {
    if (point == null) return null;
    final x = (point.$1 / 1000 * width).round().clamp(0, width - 1).toInt();
    final y = (point.$2 / 1000 * height).round().clamp(0, height - 1).toInt();
    return (x, y);
  }

  switch (action.kind) {
    case MobileAgentActionKind.click:
    case MobileAgentActionKind.longPress:
      final p = point(action.coordinate);
      if (p == null) return const _Outcome(ok: false, detail: '坐标缺失');
      return run('tap_xy', {
        'observation': screenId,
        'x': p.$1,
        'y': p.$2,
        if (action.kind == MobileAgentActionKind.longPress) 'action': 'long',
      });
    case MobileAgentActionKind.swipe:
    case MobileAgentActionKind.scroll:
      final from = point(action.coordinate);
      final to = point(action.coordinate2);
      if (from == null || to == null) return const _Outcome(ok: false, detail: '滑动坐标缺失');
      return run('tap_xy', {
        'observation': screenId,
        'x': from.$1,
        'y': from.$2,
        'action': 'swipe',
        'x2': to.$1,
        'y2': to.$2,
        'duration_ms': 400,
      });
    case MobileAgentActionKind.type:
      final id = _focusedInputId(screen);
      if (id == null) return const _Outcome(ok: false, detail: '当前没有聚焦的输入框，先点击输入框');
      return run('type', {'screen': screenId, 'id': id, 'text': action.text});
    case MobileAgentActionKind.key:
      final key = _keyName(action.text);
      if (key == null) return _Outcome(ok: false, detail: '不支持按键 ${action.text}');
      return run('key', {'key': key});
    case MobileAgentActionKind.systemButton:
      final key = switch (action.button) {
        'Back' => 'back',
        'Home' => 'home',
        'Menu' => 'recents',
        _ => null,
      };
      if (key == null) return _Outcome(ok: false, detail: '不支持系统键 ${action.button}');
      return run('key', {'key': key});
    case MobileAgentActionKind.open:
      return run('open', {'app': action.text});
    case MobileAgentActionKind.wait:
      final seconds = (action.time ?? 2).clamp(0.5, 10.0);
      await Future<void>.delayed(Duration(milliseconds: (seconds * 1000).round()));
      return _Outcome(ok: true, detail: '等待 ${seconds.toStringAsFixed(1)} 秒');
    case MobileAgentActionKind.answer:
      return _Outcome(ok: true, detail: action.text!, terminal: true, status: 'success');
    case MobileAgentActionKind.interact:
      return _Outcome(ok: false, detail: action.text!, terminal: false);
    case MobileAgentActionKind.terminate:
      final success = action.status == 'success';
      return _Outcome(
        ok: success,
        detail: action.status ?? 'terminate',
        terminal: success,
        status: success ? 'success' : 'failure',
      );
  }
}

String? _keyName(String? text) => switch (text?.toLowerCase()) {
  'back' => 'back',
  'home' => 'home',
  'menu' => 'recents',
  'recents' => 'recents',
  'notifications' => 'notifications',
  _ => null,
};

String _summary(MobileAgentAction action) {
  final target = switch (action.kind) {
    MobileAgentActionKind.click ||
    MobileAgentActionKind.longPress ||
    MobileAgentActionKind.swipe ||
    MobileAgentActionKind.scroll => action.coordinate,
    MobileAgentActionKind.type ||
    MobileAgentActionKind.open ||
    MobileAgentActionKind.answer ||
    MobileAgentActionKind.interact => action.text,
    MobileAgentActionKind.systemButton => action.button,
    MobileAgentActionKind.key => action.text,
    MobileAgentActionKind.wait => action.time,
    MobileAgentActionKind.terminate => action.status,
  };
  return '${action.kind.wire}${target == null ? '' : ' $target'}';
}

String? _screenId(String screen) => RegExp(r'屏幕 ([sb]\d+)').firstMatch(screen)?.group(1);

(int, int)? _imageSize(PhoneOperatorToolOutput output) {
  final width = output.imageWidth;
  final height = output.imageHeight;
  if (width != null && height != null && width > 0 && height > 0) return (width, height);
  final match = RegExp(r'（(\d+)×(\d+)）').firstMatch(output.text);
  if (match == null) return null;
  final w = int.tryParse(match.group(1)!);
  final h = int.tryParse(match.group(2)!);
  return w == null || h == null || w <= 0 || h <= 0 ? null : (w, h);
}

int? _focusedInputId(String screen) {
  for (final line in const LineSplitter().convert(screen)) {
    final row = PhoneOperatorElement.row.firstMatch(line.trimLeft());
    if (row == null) continue;
    final body = row[5] ?? '';
    if (body.startsWith('输入框') && body.contains('已聚焦')) {
      return int.tryParse(row[4]!);
    }
  }
  return null;
}
