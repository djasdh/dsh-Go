import 'dart:convert';

/// One action emitted by the mobile-agent VLM. Coordinates are normalized to
/// 0..1000, exactly as the upstream Mobile-Agent prompt describes.
enum MobileAgentActionKind {
  click('click'),
  longPress('long_press'),
  swipe('swipe'),
  scroll('scroll'),
  type('type'),
  key('key'),
  systemButton('system_button'),
  open('open'),
  wait('wait'),
  answer('answer'),
  interact('interact'),
  terminate('terminate');

  const MobileAgentActionKind(this.wire);
  final String wire;

  bool get needsCoordinate =>
      this == click || this == longPress || this == swipe || this == scroll;
  bool get needsCoordinate2 => this == swipe || this == scroll;
  bool get needsText =>
      this == type || this == key || this == open || this == answer || this == interact;

  static MobileAgentActionKind? fromWire(String value) {
    for (final kind in values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }
}

final class MobileAgentActionException implements Exception {
  const MobileAgentActionException(this.message);
  final String message;

  @override
  String toString() => message;
}

final class MobileAgentAction {
  const MobileAgentAction({
    required this.kind,
    this.coordinate,
    this.coordinate2,
    this.text,
    this.time,
    this.button,
    this.status,
  });

  final MobileAgentActionKind kind;
  final (int, int)? coordinate;
  final (int, int)? coordinate2;
  final String? text;
  final double? time;
  final String? button;
  final String? status;

  static final _block = RegExp(r'<tool_call>\s*(.*?)\s*</tool_call>', dotAll: true);
  static const _open = '<tool_call>';

  static MobileAgentAction parse(String output) {
    if (output.trim().isEmpty) {
      throw const MobileAgentActionException('model output is empty');
    }
    final match = _block.firstMatch(output);
    final jsonText = match != null
        ? match.group(1)!
        : output.contains(_open)
        ? output.substring(output.indexOf(_open) + _open.length).trim()
        : null;
    if (jsonText == null) {
      throw const MobileAgentActionException('no <tool_call> block');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(jsonText);
    } on FormatException {
      throw const MobileAgentActionException('invalid JSON in <tool_call>');
    }
    if (decoded is! Map) {
      throw const MobileAgentActionException('tool_call is not an object');
    }
    final arguments = decoded['arguments'];
    if (arguments is! Map) {
      throw const MobileAgentActionException('tool_call has no arguments object');
    }
    final name = arguments['action'];
    if (name is! String) {
      throw const MobileAgentActionException('tool_call has no action');
    }
    final kind = MobileAgentActionKind.fromWire(name);
    if (kind == null) {
      throw MobileAgentActionException('unsupported action: $name');
    }
    final coordinate = _point(arguments['coordinate'], 'coordinate', required: kind.needsCoordinate);
    final coordinate2 = _point(arguments['coordinate2'], 'coordinate2', required: kind.needsCoordinate2);
    final text = arguments['text'];
    if (text != null && text is! String) {
      throw const MobileAgentActionException('text must be a string');
    }
    if (kind.needsText && (text is! String || text.trim().isEmpty)) {
      throw MobileAgentActionException('${kind.wire} requires text');
    }
    final time = arguments['time'];
    if (time != null && time is! num) {
      throw const MobileAgentActionException('time must be a number');
    }
    final button = arguments['button'];
    if (button != null && button is! String) {
      throw const MobileAgentActionException('button must be a string');
    }
    final status = arguments['status'];
    if (status != null && status is! String) {
      throw const MobileAgentActionException('status must be a string');
    }
    return MobileAgentAction(
      kind: kind,
      coordinate: coordinate,
      coordinate2: coordinate2,
      text: text as String?,
      time: (time as num?)?.toDouble(),
      button: button as String?,
      status: status as String?,
    );
  }

  static (int, int)? _point(Object? value, String name, {required bool required}) {
    if (value == null) {
      if (required) throw MobileAgentActionException('$name is required');
      return null;
    }
    if (value is! List || value.length != 2 || value[0] is! num || value[1] is! num) {
      throw MobileAgentActionException('$name must be [x, y]');
    }
    final x = (value[0] as num).toDouble();
    final y = (value[1] as num).toDouble();
    if (!x.isFinite || !y.isFinite || x < 0 || y < 0 || x > 1000 || y > 1000) {
      throw MobileAgentActionException('$name must be within 0..1000');
    }
    return (x.round(), y.round());
  }
}
