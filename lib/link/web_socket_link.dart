import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../protocol/protocol.dart';
import 'pendulum_link.dart';

typedef WebSocketChannelFactory = WebSocketChannel Function(Uri uri);

/// WebSocket link to the ESP32: heartbeat every 200 ms, automatic reconnect.
class WebSocketLink implements PendulumLink {
  WebSocketLink({
    Uri? uri,
    WebSocketChannelFactory? channelFactory,
    this.reconnectDelay = const Duration(seconds: 1),
    this.connectTimeout = const Duration(seconds: 5),
  }) : _uri = uri ?? Uri.parse(esp32WebSocketUrl),
       _channelFactory = channelFactory ?? WebSocketChannel.connect;

  final Uri _uri;
  final WebSocketChannelFactory _channelFactory;
  final Duration reconnectDelay;
  final Duration connectTimeout;

  final StreamController<Telemetry> _telemetryController =
      StreamController.broadcast();
  final StreamController<Ack> _ackController = StreamController.broadcast();
  final StreamController<LinkConnectionState> _stateController =
      StreamController.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  LinkConnectionState _state = LinkConnectionState.disconnected;
  bool _wantsConnection = false;
  bool _disposed = false;
  // Bumped on every connect/disconnect so a stale connection attempt can tell it was superseded.
  int _attempt = 0;

  @override
  Stream<Telemetry> get telemetry => _telemetryController.stream;

  @override
  Stream<Ack> get acks => _ackController.stream;

  @override
  Stream<LinkConnectionState> get connectionStates => _stateController.stream;

  @override
  LinkConnectionState get connectionState => _state;

  @override
  Future<void> connect() async {
    if (_wantsConnection || _disposed) return;
    _wantsConnection = true;
    _attempt++;
    await _open();
  }

  @override
  Future<void> disconnect() async {
    _wantsConnection = false;
    _attempt++;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _closeChannel();
    _setState(LinkConnectionState.disconnected);
  }

  @override
  void send(Command command) {
    if (_state != LinkConnectionState.connected) return;
    _channel?.sink.add(command.encode());
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _telemetryController.close();
    await _ackController.close();
    await _stateController.close();
  }

  Future<void> _open() async {
    if (!_wantsConnection) return;
    final attempt = _attempt;
    _setState(LinkConnectionState.connecting);
    WebSocketChannel? channel;
    try {
      channel = _channelFactory(_uri);
      await channel.ready.timeout(connectTimeout);
    } catch (_) {
      _discardChannel(channel);
      if (attempt == _attempt) await _handleConnectionLost();
      return;
    }
    if (!_wantsConnection || attempt != _attempt) {
      _discardChannel(channel);
      return;
    }
    _channel = channel;
    _subscription = channel.stream.listen(
      _handleFrame,
      onError: (_) => _handleConnectionLost(),
      onDone: _handleConnectionLost,
      cancelOnError: true,
    );
    _heartbeatTimer = Timer.periodic(
      heartbeatInterval,
      (_) => _channel?.sink.add(heartbeatFrame),
    );
    _setState(LinkConnectionState.connected);
  }

  /// Closes a channel that never became the active one (half-open or superseded).
  void _discardChannel(WebSocketChannel? channel) {
    if (channel == null) return;
    try {
      unawaited(channel.sink.close().catchError((Object _) {}));
    } catch (_) {
      // Nothing more to do for a broken socket.
    }
  }

  void _handleFrame(dynamic frame) {
    if (frame is! String) return;
    try {
      final decoded = jsonDecode(frame);
      if (decoded is! Map<String, Object?>) return;
      switch (decoded['type']) {
        case 'telemetry':
          final telemetry = Telemetry.fromJson(decoded);
          if (telemetry != null) _telemetryController.add(telemetry);
        case 'ack':
          final ack = Ack.fromJson(decoded);
          if (ack != null) _ackController.add(ack);
      }
    } catch (_) {
      // Malformed frames are dropped.
    }
  }

  Future<void> _handleConnectionLost() async {
    await _closeChannel();
    if (_disposed) return;
    _setState(LinkConnectionState.disconnected);
    if (_wantsConnection && _reconnectTimer == null) {
      _reconnectTimer = Timer(reconnectDelay, () {
        _reconnectTimer = null;
        unawaited(_open());
      });
    }
  }

  Future<void> _closeChannel() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    final subscription = _subscription;
    final channel = _channel;
    _subscription = null;
    _channel = null;
    await subscription?.cancel();
    try {
      await channel?.sink.close();
    } catch (_) {
      // Closing an already broken socket may throw; nothing to do.
    }
  }

  void _setState(LinkConnectionState state) {
    if (_state == state) return;
    _state = state;
    if (!_stateController.isClosed) _stateController.add(state);
  }
}
