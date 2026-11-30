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

/// Phone to device command. `set_target` is the only one with an extra field.
class Command {
  const Command._(this.id, this.kind, this.targetCartPositionMeters);

  const Command.swingUp(int id) : this._(id, CommandKind.swingUp, null);
  const Command.holdUpright(int id) : this._(id, CommandKind.holdUpright, null);
  const Command.idle(int id) : this._(id, CommandKind.idle, null);
  const Command.emergencyStop(int id)
    : this._(id, CommandKind.emergencyStop, null);
  const Command.setTarget(int id, double targetCartPositionMeters)
    : this._(id, CommandKind.setTarget, targetCartPositionMeters);

  final int id;
  final CommandKind kind;
  final double? targetCartPositionMeters;

  /// False for a `set_target` with a NaN or infinite target: such a command is never sent.
  bool get hasSendableTarget =>
      kind != CommandKind.setTarget ||
      (targetCartPositionMeters?.isFinite ?? false);

  /// Parses a command line (used in tests); null if invalid.
  static Command? tryDecode(String text) {
    final fields = text.trim().split(',');
    if (fields.length < 2) return null;
    final kind = CommandKind.fromWireName(fields[0]);
    final id = int.tryParse(fields[1]);
    if (kind == null || id == null) return null;
    if (kind == CommandKind.setTarget) {
      if (fields.length != 3) return null;
      final target = double.tryParse(fields[2]);
      if (target == null || !target.isFinite) return null;
      return Command.setTarget(id, target);
    }
    return fields.length == 2 ? Command._(id, kind, null) : null;
  }

  /// One text line: `set_target,<id>,<meters, 4 decimals>` or `<command>,<id>`, ending with a newline.
  String encode() {
    final target = targetCartPositionMeters;
    if (kind != CommandKind.setTarget || target == null) {
      return '${kind.wireName},$id\n';
    }
    final meters = target.toStringAsFixed(4);
    return 'set_target,$id,${meters == '-0.0000' ? '0.0000' : meters}\n';
  }

  @override
  String toString() => encode();
}

/// Hands out increasing command ids.
class CommandIdGenerator {
  int _lastId = 0;

  int next() => ++_lastId;
}

/// `heartbeat` line, sent every 200 ms.
const String heartbeatLine = 'heartbeat\n';
