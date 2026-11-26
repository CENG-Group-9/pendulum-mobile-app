import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pendulum_mobile_app/link/pendulum_link.dart';
import 'package:pendulum_mobile_app/link/web_socket_link.dart';
import 'package:pendulum_mobile_app/protocol/protocol.dart';

const String _validTelemetryFrame =
    '{"type":"telemetry","time_ms":1,'
    '"cart_position_normalized":0.1,"cart_velocity_normalized_per_second":0,'
    '"rod_angle_degrees":1,"rod_angular_velocity_degrees_per_second":0,'
    '"target_cart_position_normalized":0,"mode":"stabilize","controller":"lqr","fault":null}';

/// Local WebSocket server standing in for the ESP32 (real sockets on loopback).
class _FakeEsp32 {
  late final HttpServer _server;
  final List<String> received = [];
  final List<DateTime> heartbeatTimes = [];
  WebSocket? socket;

  Uri get uri => Uri.parse('ws://127.0.0.1:${_server.port}/ws');

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final connected = await WebSocketTransformer.upgrade(request);
      socket = connected;
      connected.listen((message) {
        received.add(message as String);
        if (message == heartbeatFrame) heartbeatTimes.add(DateTime.now());
      });
    });
  }

  Future<void> stop() async {
    await socket?.close();
    await _server.close(force: true);
  }
}

void main() {
  test('sends heartbeats every 200 ms and ignores malformed frames', () async {
    final server = _FakeEsp32();
    await server.start();
    final link = WebSocketLink(uri: server.uri);
    final telemetry = <Telemetry>[];
    link.telemetry.listen(telemetry.add);

    await link.connect();
    expect(link.connectionState, LinkConnectionState.connected);

    // Wait for the server side of the socket, then feed it good and bad frames.
    while (server.socket == null) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    server.socket!
      ..add('garbage')
      ..add('{"type":"telemetry"}')
      ..add('[1,2,3]')
      ..add(utf8.encode('binary'))
      ..add('{"type":"ack"}')
      ..add(_validTelemetryFrame);
    await Future<void>.delayed(const Duration(milliseconds: 1100));

    expect(telemetry.length, 1);
    expect(telemetry.single.cartPositionNormalized, 0.1);
    expect(link.connectionState, LinkConnectionState.connected);

    final times = server.heartbeatTimes;
    expect(times.length, inInclusiveRange(4, 6));
    for (var index = 1; index < times.length; index++) {
      final gapMilliseconds = times[index]
          .difference(times[index - 1])
          .inMilliseconds;
      expect(gapMilliseconds, inInclusiveRange(120, 320));
    }

    link.send(const Command.setTarget(7, 0.25));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(
      server.received.any(
        (frame) => frame.contains('"id":7') && frame.contains('set_target'),
      ),
      isTrue,
    );

    await link.dispose();
    await server.stop();
  });

  test('reconnects after the server goes away and comes back', () async {
    final server = _FakeEsp32();
    await server.start();
    final link = WebSocketLink(
      uri: server.uri,
      reconnectDelay: const Duration(milliseconds: 100),
    );
    final states = <LinkConnectionState>[];
    link.connectionStates.listen(states.add);

    await link.connect();
    while (server.socket == null) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await server.socket!.close();
    await Future<void>.delayed(const Duration(milliseconds: 600));

    expect(states, contains(LinkConnectionState.disconnected));
    expect(link.connectionState, LinkConnectionState.connected);

    await link.dispose();
    await server.stop();
  });

  test(
    'connect then immediate disconnect leaves the link disconnected',
    () async {
      final server = _FakeEsp32();
      await server.start();
      final link = WebSocketLink(uri: server.uri);
      final connecting = link.connect();
      await link.disconnect();
      await connecting;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(link.connectionState, LinkConnectionState.disconnected);
      await link.dispose();
      await server.stop();
    },
  );
}
