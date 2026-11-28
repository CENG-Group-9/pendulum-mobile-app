import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../control/target_logic.dart';
import '../link/pendulum_link.dart';
import '../link/simulated_link.dart';
import '../link/web_socket_link.dart';
import '../protocol/protocol.dart';
import 'command_feedback.dart';

enum LinkKind { simulation, esp32 }

/// Delivery state of the last emergency stop request.
enum EmergencyStopState { none, pending, acknowledged, failed }

/// Button actions that can be blocked, for the "why is it disabled" message.
enum ControlAction { swingUp, holdUpright, stop, holdMove, centerTarget, tilt }

typedef LinkFactory = PendulumLink Function(LinkKind kind);

PendulumLink createDefaultLink(LinkKind kind) {
  switch (kind) {
    case LinkKind.simulation:
      return SimulatedLink();
    case LinkKind.esp32:
      return WebSocketLink();
  }
}

/// Owns the active link and turns UI input into commands. UI listens to it.
class PendulumSession extends ChangeNotifier with WidgetsBindingObserver {
  PendulumSession({
    this.linkFactory = createDefaultLink,
    this.useAccelerometer = true,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const double _tiltSmoothing = 0.3;
  static const double _maxTickSeconds = 0.2;
  static const Duration staleTelemetryAfter = Duration(milliseconds: 500);
  static const Duration emergencyRetryInterval = Duration(milliseconds: 200);
  static const int emergencyMaxAttempts = 10;
  static const Duration blockedMessageDuration = Duration(seconds: 4);

  final LinkFactory linkFactory;
  final bool useAccelerometer;
  final DateTime Function() _now;
  final CommandIdGenerator _idGenerator = CommandIdGenerator();
  final HoldTargetController _holdController = HoldTargetController();

  PendulumLink? _link;
  LinkKind _linkKind = LinkKind.simulation;
  StreamSubscription<Telemetry>? _telemetrySubscription;
  StreamSubscription<Ack>? _ackSubscription;
  StreamSubscription<LinkConnectionState>? _stateSubscription;
  StreamSubscription<AccelerometerEvent>? _accelerometerSubscription;
  Timer? _targetTimer;
  Timer? _emergencyTimer;
  Timer? _feedbackTimer;

  int _generation = 0;
  bool _disposed = false;
  bool _observingLifecycle = false;

  Telemetry? _telemetry;
  DateTime? _telemetryReceivedAt;
  Ack? _lastAck;
  LinkConnectionState _connectionState = LinkConnectionState.disconnected;
  bool _tiltEnabled = false;
  double? _smoothedRollDegrees;
  DateTime? _lastTickAt;
  bool _wasStabilizing = false;
  bool _wasMovable = false;

  Command? _pendingEmergencyStop;
  int _emergencyAttempts = 0;
  EmergencyStopState _emergencyState = EmergencyStopState.none;
  CommandFeedback? _feedback;

  LinkKind get linkKind => _linkKind;
  Telemetry? get telemetry => _telemetry;
  Ack? get lastAck => _lastAck;
  LinkConnectionState get connectionState => _connectionState;
  bool get tiltEnabled => _tiltEnabled;
  HoldDirection get holdDirection => _holdController.direction;
  EmergencyStopState get emergencyStopState => _emergencyState;
  CommandFeedback? get feedback => _feedback;
  bool get isLinkConnected =>
      _link?.connectionState == LinkConnectionState.connected;

  /// True only for fresh telemetry (newer than 500 ms) that reports `stabilize`.
  bool get isStabilizing {
    final receivedAt = _telemetryReceivedAt;
    if (_telemetry?.mode != PendulumMode.stabilize || receivedAt == null) {
      return false;
    }
    return _now().difference(receivedAt) <= staleTelemetryAfter;
  }

  PendulumMode? get _freshMode {
    final receivedAt = _telemetryReceivedAt;
    if (_telemetry == null || receivedAt == null) return null;
    if (_now().difference(receivedAt) > staleTelemetryAfter) return null;
    return _telemetry?.mode;
  }

  /// Sola / Sağa / Merkeze al / Eğim modu work in fresh `idle` and `stabilize`.
  bool get canMoveCart {
    final mode = _freshMode;
    return !_emergencyNotCleared &&
        (mode == PendulumMode.idle || mode == PendulumMode.stabilize);
  }

  /// An emergency stop is pending or acknowledged and Durdur has not released it yet.
  bool get _emergencyNotCleared =>
      _pendingEmergencyStop != null ||
      _emergencyState == EmergencyStopState.pending ||
      _emergencyState == EmergencyStopState.acknowledged;

  /// True while Dik tut is on (fresh `stabilize` or `swing_up`): pressing it again switches it off.
  bool get isHoldingUpright {
    final mode = _freshMode;
    return mode == PendulumMode.stabilize || mode == PendulumMode.swingUp;
  }

  Future<void> start() {
    if (!_observingLifecycle) {
      _observingLifecycle = true;
      WidgetsBinding.instance.addObserver(this);
    }
    return selectLink(_linkKind);
  }

  /// Switches the link. Concurrent calls are serialized: only the last one stays alive.
  Future<void> selectLink(LinkKind kind) async {
    if (_disposed) return;
    final generation = ++_generation;
    _linkKind = kind;
    _telemetry = null;
    _telemetryReceivedAt = null;
    _lastAck = null;
    _clearFeedback();
    _releaseInputs();
    _wasStabilizing = false;
    _wasMovable = false;
    notifyListeners();

    await _detachLink();
    if (_disposed || generation != _generation) return;

    final link = linkFactory(kind);
    _link = link;
    _connectionState = link.connectionState;
    _telemetrySubscription = link.telemetry.listen(_handleTelemetry);
    _ackSubscription = link.acks.listen(_handleAck);
    _stateSubscription = link.connectionStates.listen(_handleConnectionState);
    _targetTimer = Timer.periodic(setTargetInterval, (_) => _targetTick());
    notifyListeners();
    await link.connect();
  }

  void swingUp() =>
      _sendLabeledCommand(Command.swingUp(_idGenerator.next()), 'Swing-up');

  /// Toggle: switches holding off with `idle` while it is on, otherwise sends `hold_upright`.
  void holdUpright() {
    final reason = blockedReason(ControlAction.holdUpright);
    if (reason != null) {
      reportBlocked('Dik tut', reason);
      return;
    }
    if (isHoldingUpright) {
      _releaseInputs();
      _sendLabeledCommand(Command.idle(_idGenerator.next()), 'Dik tut kapat');
    } else {
      _sendLabeledCommand(Command.holdUpright(_idGenerator.next()), 'Dik tut');
    }
  }

  String? _cartMoveBlockedReason() {
    if (canMoveCart) return null;
    if (_emergencyNotCleared) return "Önce Durdur'a basın";
    switch (_freshMode) {
      case PendulumMode.swingUp:
        return 'Swing-up sürüyor';
      case PendulumMode.fault:
      case PendulumMode.emergencyStop:
        return "Önce Durdur'a basın";
      default:
        return 'Önce sarkaç dik olmalı';
    }
  }

  /// Turkish reason why [action] cannot run now, or null when it can.
  String? blockedReason(ControlAction action) {
    if (!isLinkConnected) return 'Bağlantı yok';
    if (_pendingEmergencyStop != null) {
      return 'ACİL DUR gönderiliyor, bekleyin';
    }
    switch (action) {
      case ControlAction.swingUp:
      case ControlAction.stop:
        return null;
      case ControlAction.holdUpright:
        // Dik tut may send `idle`, which would release an emergency stop: never guess.
        if (_emergencyNotCleared) return "Önce Durdur'a basın";
        final mode = _freshMode;
        if (mode == null) return 'Telemetri yok';
        if (mode == PendulumMode.emergencyStop || mode == PendulumMode.fault) {
          return "Önce Durdur'a basın";
        }
        return null;
      case ControlAction.holdMove:
        if (_tiltEnabled) return 'Eğim modu açıkken kullanılamaz';
        return _cartMoveBlockedReason();
      case ControlAction.centerTarget:
        return _cartMoveBlockedReason();
      case ControlAction.tilt:
        if (_tiltEnabled) return null;
        return _cartMoveBlockedReason();
    }
  }

  /// Shows why a disabled button did nothing, in the status line for a few seconds.
  void reportBlocked(String label, String reason) {
    if (_disposed) return;
    // A pending e-stop, or its line while still awaiting the ack, is never replaced by a blocked tap.
    final isEmergencyStopAwaitingAck =
        _feedback?.label == 'ACİL DUR' &&
        _feedback?.status == CommandFeedbackStatus.sent;
    if (_pendingEmergencyStop != null || isEmergencyStopAwaitingAck) {
      return;
    }
    _feedback = CommandFeedback(
      label: label,
      status: CommandFeedbackStatus.blocked,
      message: reason,
    );
    _feedbackTimer?.cancel();
    _feedbackTimer = Timer(blockedMessageDuration, () {
      if (_feedback?.status == CommandFeedbackStatus.blocked) {
        _feedback = null;
        if (!_disposed) notifyListeners();
      }
    });
    notifyListeners();
  }

  void centerTarget() {
    if (!canMoveCart) return;
    _holdController.setTarget(0);
    _sendLabeledCommand(
      Command.setTarget(_idGenerator.next(), 0),
      'Merkeze al',
    );
  }

  /// `idle`. Ignored while an emergency stop is still waiting to be delivered.
  void stop() {
    _releaseInputs();
    if (_pendingEmergencyStop != null) return;
    _emergencyState = EmergencyStopState.none;
    _sendLabeledCommand(Command.idle(_idGenerator.next()), 'Durdur');
    notifyListeners();
  }

  /// Queues `emergency_stop` and keeps sending it until acked, also across reconnects.
  void emergencyStop() {
    _releaseInputs();
    final command = Command.emergencyStop(_idGenerator.next());
    _pendingEmergencyStop = command;
    _setFeedback(
      CommandFeedback(
        label: 'ACİL DUR',
        status: CommandFeedbackStatus.sent,
        id: command.id,
      ),
    );
    _emergencyAttempts = 0;
    _emergencyState = EmergencyStopState.pending;
    _emergencyTimer?.cancel();
    _emergencyTimer = Timer.periodic(
      emergencyRetryInterval,
      (_) => _attemptEmergencyStop(),
    );
    _attemptEmergencyStop();
    notifyListeners();
  }

  void startHold(HoldDirection direction) {
    if (_tiltEnabled || !isLinkConnected || !canMoveCart) return;
    // Idle jog starts from where the cart is; stabilize continues from the reported target.
    final startTarget = _telemetry?.mode == PendulumMode.idle
        ? _telemetry?.cartPositionNormalized
        : _telemetry?.targetCartPositionNormalized;
    _holdController.startHold(direction, startTarget ?? 0);
    _lastTickAt = _now();
    notifyListeners();
  }

  void stopHold() {
    if (!_holdController.isHolding) return;
    _holdController.stopHold();
    notifyListeners();
  }

  void toggleTilt() {
    if (_tiltEnabled) {
      _setTiltEnabled(false);
    } else if (isLinkConnected && canMoveCart) {
      _setTiltEnabled(true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _releaseInputs();
  }

  void _handleTelemetry(Telemetry telemetry) {
    _telemetry = telemetry;
    _telemetryReceivedAt = _now();
    if (telemetry.mode != PendulumMode.stabilize &&
        telemetry.mode != PendulumMode.idle) {
      _releaseInputs();
    }
    notifyListeners();
  }

  void _handleAck(Ack ack) {
    _lastAck = ack;
    final feedback = _feedback;
    if (feedback != null &&
        feedback.id == ack.id &&
        feedback.status == CommandFeedbackStatus.sent) {
      _feedback = feedback.copyWith(
        status: ack.accepted
            ? CommandFeedbackStatus.accepted
            : CommandFeedbackStatus.rejected,
        message: ack.reason,
      );
    }
    final pending = _pendingEmergencyStop;
    if (pending != null && ack.id == pending.id) {
      _pendingEmergencyStop = null;
      _emergencyTimer?.cancel();
      _emergencyTimer = null;
      _emergencyState = EmergencyStopState.acknowledged;
    }
    notifyListeners();
  }

  void _handleConnectionState(LinkConnectionState state) {
    _connectionState = state;
    if (state == LinkConnectionState.connected) {
      _attemptEmergencyStop();
    } else {
      _releaseInputs();
    }
    notifyListeners();
  }

  void _attemptEmergencyStop() {
    final command = _pendingEmergencyStop;
    if (command == null || !isLinkConnected) return;
    if (_emergencyAttempts >= emergencyMaxAttempts) {
      _pendingEmergencyStop = null;
      _emergencyTimer?.cancel();
      _emergencyTimer = null;
      _emergencyState = EmergencyStopState.failed;
      if (_feedback?.id == command.id) {
        _feedback = _feedback?.copyWith(
          status: CommandFeedbackStatus.rejected,
          message: 'onay alınamadı',
        );
      }
      notifyListeners();
      return;
    }
    _emergencyAttempts++;
    _link?.send(command);
  }

  /// Sends a button command and records it for the status line.
  void _sendLabeledCommand(Command command, String label) {
    if (_pendingEmergencyStop != null) {
      reportBlocked(label, 'ACİL DUR gönderiliyor, bekleyin');
      return;
    }
    if (!isLinkConnected) {
      reportBlocked(label, 'Bağlantı yok');
      return;
    }
    _setFeedback(
      CommandFeedback(
        label: label,
        status: CommandFeedbackStatus.sent,
        id: command.id,
      ),
    );
    _link?.send(command);
    notifyListeners();
  }

  void _setFeedback(CommandFeedback feedback) {
    _feedbackTimer?.cancel();
    _feedbackTimer = null;
    _feedback = feedback;
  }

  void _clearFeedback() {
    _feedbackTimer?.cancel();
    _feedbackTimer = null;
    _feedback = null;
  }

  void _sendUserCommand(Command command) {
    if (_pendingEmergencyStop != null) return;
    _link?.send(command);
  }

  void _releaseInputs() {
    final wasHolding = _holdController.isHolding;
    _holdController.stopHold();
    final wasTilting = _tiltEnabled;
    _setTiltEnabled(false);
    if (wasHolding && !wasTilting && !_disposed) notifyListeners();
  }

  /// Runs at 20 Hz: sends `set_target` while a button is held or tilt mode is on.
  void _targetTick() {
    final current = _now();
    final previous = _lastTickAt;
    _lastTickAt = current;
    final elapsedSeconds = previous == null
        ? 0.0
        : (current.difference(previous).inMicroseconds / 1e6).clamp(
            0.0,
            _maxTickSeconds,
          );

    final stabilizing = isStabilizing;
    final movable = canMoveCart;
    if (stabilizing != _wasStabilizing || movable != _wasMovable) {
      _wasStabilizing = stabilizing;
      _wasMovable = movable;
      notifyListeners();
    }
    if (!isLinkConnected || !movable) {
      if (_holdController.isHolding || _tiltEnabled) _releaseInputs();
      return;
    }
    if (_holdController.isHolding) {
      final target = _holdController.advance(elapsedSeconds);
      _sendUserCommand(Command.setTarget(_idGenerator.next(), target));
    } else if (_tiltEnabled && _smoothedRollDegrees != null) {
      final target = targetFromRollDegrees(_smoothedRollDegrees!);
      _holdController.setTarget(target);
      _sendUserCommand(Command.setTarget(_idGenerator.next(), target));
    }
  }

  void _setTiltEnabled(bool enabled) {
    if (_tiltEnabled == enabled) return;
    _tiltEnabled = enabled;
    _smoothedRollDegrees = null;
    _accelerometerSubscription?.cancel();
    _accelerometerSubscription = null;
    if (enabled && useAccelerometer) {
      _holdController.stopHold();
      try {
        _accelerometerSubscription = accelerometerEventStream().listen(
          _handleAccelerometer,
          onError: (_) => _setTiltEnabled(false),
        );
      } catch (_) {
        _tiltEnabled = false;
      }
    }
    if (!_disposed) notifyListeners();
  }

  void _handleAccelerometer(AccelerometerEvent event) {
    final roll = rollDegreesFromAcceleration(
      accelerationX: event.x,
      accelerationY: event.y,
      accelerationZ: event.z,
    );
    final previous = _smoothedRollDegrees;
    _smoothedRollDegrees = previous == null
        ? roll
        : previous + _tiltSmoothing * (roll - previous);
  }

  /// Detaches the current link synchronously (fields are cleared before the first await).
  Future<void> _detachLink() async {
    _targetTimer?.cancel();
    _targetTimer = null;
    final subscriptions = [
      _telemetrySubscription,
      _ackSubscription,
      _stateSubscription,
    ];
    final link = _link;
    _telemetrySubscription = null;
    _ackSubscription = null;
    _stateSubscription = null;
    _link = null;
    for (final subscription in subscriptions) {
      // Not awaited: cancelling a listener must not block the switch.
      unawaited(subscription?.cancel() ?? Future<void>.value());
    }
    await link?.dispose();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    if (_observingLifecycle) WidgetsBinding.instance.removeObserver(this);
    _targetTimer?.cancel();
    _emergencyTimer?.cancel();
    _feedbackTimer?.cancel();
    _accelerometerSubscription?.cancel();
    _telemetrySubscription?.cancel();
    _ackSubscription?.cancel();
    _stateSubscription?.cancel();
    _link?.dispose();
    super.dispose();
  }
}
