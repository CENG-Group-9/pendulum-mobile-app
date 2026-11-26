import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pendulum_mobile_app/protocol/protocol.dart';

const String _validTelemetry = '''
{
  "type": "telemetry",
  "time_ms": 123456,
  "cart_position_normalized": 0.12,
  "cart_velocity_normalized_per_second": -0.05,
  "rod_angle_degrees": 1.8,
  "rod_angular_velocity_degrees_per_second": -12.0,
  "target_cart_position_normalized": 0.10,
  "mode": "stabilize",
  "controller": "lqr",
  "fault": null
}
''';

Map<String, Object?> _telemetryJson() =>
    jsonDecode(_validTelemetry) as Map<String, Object?>;

void main() {
  group('Telemetry', () {
    test('decodes the example frame from docs/protocol.md', () {
      final telemetry = Telemetry.tryDecode(_validTelemetry)!;
      expect(telemetry.timeMilliseconds, 123456);
      expect(telemetry.cartPositionNormalized, 0.12);
      expect(telemetry.cartVelocityNormalizedPerSecond, -0.05);
      expect(telemetry.rodAngleDegrees, 1.8);
      expect(telemetry.rodAngularVelocityDegreesPerSecond, -12.0);
      expect(telemetry.targetCartPositionNormalized, 0.10);
      expect(telemetry.mode, PendulumMode.stabilize);
      expect(telemetry.controller, ControllerKind.lqr);
      expect(telemetry.fault, isNull);
    });

    test('round-trips through encode and decode', () {
      final original = Telemetry.tryDecode(_validTelemetry)!;
      final decoded = Telemetry.tryDecode(original.encode())!;
      expect(decoded.toJson(), original.toJson());
    });

    test('accepts integer numbers and a fault string', () {
      final json = _telemetryJson()
        ..['cart_position_normalized'] = 1
        ..['fault'] = 'limit_switch_right'
        ..['mode'] = 'fault';
      final telemetry = Telemetry.fromJson(json)!;
      expect(telemetry.cartPositionNormalized, 1.0);
      expect(telemetry.fault, 'limit_switch_right');
      expect(telemetry.mode, PendulumMode.fault);
    });

    test('rejects broken and non-object input without throwing', () {
      for (final text in [
        '',
        'not json',
        '[]',
        '42',
        'null',
        '{"type":"telemetry"',
        '"x"',
      ]) {
        expect(Telemetry.tryDecode(text), isNull, reason: text);
      }
    });

    test(
      'rejects each missing required field, but a missing fault means null',
      () {
        for (final key in _telemetryJson().keys) {
          final json = _telemetryJson()..remove(key);
          if (key == 'fault') {
            expect(Telemetry.fromJson(json)!.fault, isNull);
          } else {
            expect(Telemetry.fromJson(json), isNull, reason: 'missing $key');
          }
        }
      },
    );

    test('rejects wrong types and unknown enum values', () {
      final badValues = <String, Object?>{
        'time_ms': '123',
        'cart_position_normalized': '0.1',
        'cart_velocity_normalized_per_second': null,
        'rod_angle_degrees': true,
        'rod_angular_velocity_degrees_per_second': [1],
        'target_cart_position_normalized': {},
        'mode': 'flying',
        'controller': 7,
        'fault': 5,
        'type': 'ack',
      };
      badValues.forEach((key, value) {
        final json = _telemetryJson()..[key] = value;
        expect(Telemetry.fromJson(json), isNull, reason: 'bad $key');
      });
    });

    test('clamps position and target and wraps the angle instead of dropping the frame', () {
      final telemetry = Telemetry.fromJson(
        _telemetryJson()
          ..['cart_position_normalized'] = 1.5
          ..['target_cart_position_normalized'] = -2
          ..['rod_angle_degrees'] = 270
          ..['mode'] = 'fault'
          ..['fault'] = 'limit_switch_right',
      )!;
      expect(telemetry.cartPositionNormalized, 1.0);
      expect(telemetry.targetCartPositionNormalized, -1.0);
      expect(telemetry.rodAngleDegrees, -90.0);
      expect(telemetry.fault, 'limit_switch_right');
      expect(
        Telemetry.fromJson(_telemetryJson()..['rod_angle_degrees'] = -180)!
            .rodAngleDegrees,
        180.0,
      );
      expect(
        Telemetry.fromJson(_telemetryJson()..['rod_angle_degrees'] = 540)!
            .rodAngleDegrees,
        180.0,
      );
    });
  });

  group('Command', () {
    test('set_target matches the documented frame', () {
      final frame = jsonDecode(const Command.setTarget(17, 0.35).encode());
      expect(frame, {
        'type': 'command',
        'id': 17,
        'command': 'set_target',
        'target_cart_position_normalized': 0.35,
      });
    });

    test('commands without extra fields carry no target', () {
      final frame = jsonDecode(
        const Command.emergencyStop(3).encode(),
      ) as Map<String, Object?>;
      expect(frame, {'type': 'command', 'id': 3, 'command': 'emergency_stop'});
    });

    test('every command kind round-trips', () {
      final commands = [
        const Command.swingUp(1),
        const Command.holdUpright(2),
        const Command.setTarget(3, -0.4),
        const Command.idle(4),
        const Command.emergencyStop(5),
      ];
      for (final command in commands) {
        final decoded = Command.tryDecode(command.encode())!;
        expect(decoded.id, command.id);
        expect(decoded.kind, command.kind);
        expect(
          decoded.targetCartPositionNormalized,
          command.targetCartPositionNormalized,
        );
      }
    });

    test('rejects bad command frames', () {
      expect(Command.tryDecode('nope'), isNull);
      expect(
        Command.tryDecode('{"type":"command","id":1,"command":"fly"}'),
        isNull,
      );
      expect(Command.tryDecode('{"type":"command","command":"idle"}'), isNull);
      expect(
        Command.tryDecode('{"type":"command","id":"1","command":"idle"}'),
        isNull,
      );
      expect(
        Command.tryDecode('{"type":"command","id":1.5,"command":"idle"}'),
        isNull,
      );
      expect(
        Command.tryDecode('{"type":"command","id":1,"command":"set_target"}'),
        isNull,
      );
      expect(
        Command.tryDecode(
          '{"type":"command","id":1,"command":"set_target","target_cart_position_normalized":"x"}',
        ),
        isNull,
      );
    });

    test('ids increase', () {
      final generator = CommandIdGenerator();
      expect(generator.next(), 1);
      expect(generator.next(), 2);
    });

    test('heartbeat frame is the documented object', () {
      expect(jsonDecode(heartbeatFrame), {'type': 'heartbeat'});
    });
  });

  group('Ack', () {
    test('decodes accepted and rejected acks', () {
      final accepted = Ack.tryDecode(
        '{"type":"ack","id":17,"accepted":true,"reason":null}',
      )!;
      expect(accepted.id, 17);
      expect(accepted.accepted, isTrue);
      expect(accepted.reason, isNull);
      final rejected = Ack.tryDecode(
        '{"type":"ack","id":18,"accepted":false,"reason":"rod_not_upright"}',
      )!;
      expect(rejected.accepted, isFalse);
      expect(rejected.reason, 'rod_not_upright');
    });

    test('round-trips and rejects bad frames', () {
      const ack = Ack(id: 2, accepted: false, reason: 'x');
      expect(Ack.tryDecode(ack.encode())!.reason, 'x');
      expect(Ack.tryDecode('{"type":"ack","id":1}'), isNull);
      expect(Ack.tryDecode('{"type":"ack","id":1,"accepted":"yes"}'), isNull);
      expect(Ack.tryDecode('{"type":"ack","accepted":true}'), isNull);
      expect(
        Ack.tryDecode('{"type":"ack","id":1,"accepted":true,"reason":3}'),
        isNull,
      );
      expect(Ack.tryDecode('garbage'), isNull);
    });
  });
}
