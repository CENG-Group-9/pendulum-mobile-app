import 'dart:convert';

import 'json_fields.dart';

enum CommandKind {
  swingUp('swing_up'),
  holdUpright('hold_upright'),
  setTarget('set_target'),
  idle('idle'),
  emergencyStop('emergency_stop');

  const CommandKind(this.wireName);

  final String wireName;

  static CommandKind? fromWireName(String? wireName) {
    for (final kind in values) {
      if (kind.wireName == wireName) return kind;
    }
    return null;
  }
}

/// Phone to ESP32 command. `set_target` is the only one with an extra field.
class Command {
  const Command._(this.id, this.kind, this.targetCartPositionNormalized);

  const Command.swingUp(int id) : this._(id, CommandKind.swingUp, null);
  const Command.holdUpright(int id) : this._(id, CommandKind.holdUpright, null);
  const Command.idle(int id) : this._(id, CommandKind.idle, null);
  const Command.emergencyStop(int id)
    : this._(id, CommandKind.emergencyStop, null);
  const Command.setTarget(int id, double targetCartPositionNormalized)
    : this._(id, CommandKind.setTarget, targetCartPositionNormalized);

  final int id;
  final CommandKind kind;
  final double? targetCartPositionNormalized;

  /// Parses a command frame (used on the simulator side and in tests); null if invalid.
  static Command? tryDecode(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, Object?>) return null;
      return fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  static Command? fromJson(Map<String, Object?> json) {
    if (json['type'] != 'command') return null;
    final id = readInt(json, 'id');
    final kind = CommandKind.fromWireName(readString(json, 'command'));
    if (id == null || kind == null) return null;
    if (kind == CommandKind.setTarget) {
      final target = readDouble(json, 'target_cart_position_normalized');
      if (target == null) return null;
      return Command.setTarget(id, target);
    }
    return Command._(id, kind, null);
  }

  Map<String, Object?> toJson() => {
    'type': 'command',
    'id': id,
    'command': kind.wireName,
    if (kind == CommandKind.setTarget)
      'target_cart_position_normalized': targetCartPositionNormalized,
  };

  String encode() => jsonEncode(toJson());

  @override
  String toString() => encode();
}

/// Hands out increasing command ids.
class CommandIdGenerator {
  int _lastId = 0;

  int next() => ++_lastId;
}

/// `heartbeat` frame, sent every 200 ms.
const String heartbeatFrame = '{"type":"heartbeat"}';
