/// Physical and protocol limits shared by the simulator, controls and UI.
const double rodLengthMeters = 0.335;
const double railHalfTravelMeters = 0.42;
const double railTotalLengthMeters = 1.0;
const double targetLimitNormalized = 0.9;
const double gravityMetersPerSecondSquared = 9.81;

/// Rig geometry (mechanical drawings), used by the simulator and the 3D twin.
const double railTopHeightMeters = 0.47;
const double pivotOffsetFromRailMeters = 0.09;
const double rodDiameterMeters = 0.008;
const double tipDiscDiameterMeters = 0.06;

const String esp32WebSocketUrl = 'ws://192.168.4.1:80/ws';
const Duration heartbeatInterval = Duration(milliseconds: 200);
const Duration setTargetInterval = Duration(milliseconds: 50);
