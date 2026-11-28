import 'dart:math' as math;

import '../protocol/physical_constants.dart';

/// Every physical and controller constant of the simulated rig, with its source.
/// "Datasheet" = part specification, "measured" = from the rig drawings, "assumed" = plausible
/// engineering estimate that should be replaced by a measurement when the rig is available.

// --- Rod (brass, 8 mm diameter, 335 mm long) and tip disc ---

/// Brass density (handbook value for CuZn37).
const double brassDensityKilogramsPerCubicMeter = 8500;

/// Mass of the 8 mm brass rod: density * pi * r^2 * L = 0.143 kg.
const double rodMassKilograms =
    brassDensityKilogramsPerCubicMeter *
    math.pi *
    rodDiameterMeters *
    rodDiameterMeters /
    4 *
    rodLengthMeters;

/// Tip disc of 60 mm diameter; assumed 2.5 mm thick brass = 0.060 kg.
const double tipDiscThicknessMeters = 0.0025;
const double tipDiscMassKilograms =
    brassDensityKilogramsPerCubicMeter *
    math.pi *
    tipDiscDiameterMeters *
    tipDiscDiameterMeters /
    4 *
    tipDiscThicknessMeters;

/// Rod plus disc, total mass.
const double pendulumMassKilograms = rodMassKilograms + tipDiscMassKilograms;

/// Pivot to centre of mass: rod centre at L/2, disc centre at L.
const double pendulumCentreOfMassMeters =
    (rodMassKilograms * rodLengthMeters / 2 +
        tipDiscMassKilograms * rodLengthMeters) /
    pendulumMassKilograms;

/// Moment of inertia about the pivot: slender rod (m L^2 / 3) + disc as point mass at L plus its
/// own inertia about a diameter (m r^2 / 4).
const double pendulumInertiaKilogramMetersSquared =
    rodMassKilograms * rodLengthMeters * rodLengthMeters / 3 +
    tipDiscMassKilograms * rodLengthMeters * rodLengthMeters +
    tipDiscMassKilograms * tipDiscDiameterMeters * tipDiscDiameterMeters / 16;

// --- Pivot friction (assumed, tuned so a rod released from horizontal rings down in ~30 s) ---

const double pivotViscousFrictionNewtonMeterSecondsPerRadian = 0.003;
const double pivotCoulombFrictionNewtonMeters = 0.001;
const double pivotCoulombSmoothingRadiansPerSecond = 0.05;

// --- Cart and rail ---

/// Carriage, motor-side belt clamp, bearings and encoder wiring (assumed, between 0.8 and 1.0 kg).
const double cartMassKilograms = 0.9;

/// Linear-bearing rail friction (assumed): roughly 0.12 of the cart weight, plus belt drag.
const double railCoulombFrictionNewtons = 1.2;
const double railViscousFrictionNewtonSecondsPerMeter = 1.5;
const double railCoulombSmoothingMetersPerSecond = 0.005;

/// Extra damping while the driver is off: stepper detent and belt drag (assumed).
const double idleDampingNewtonSecondsPerMeter = 15;
const double emergencyStopDampingNewtonSecondsPerMeter = 40;

// --- Actuator: NEMA 23, 1.45 Nm holding torque, GT2 belt, 20-tooth pulley ---

/// Datasheet holding torque of the NEMA 23.
const double motorTorqueNewtonMeters = 1.45;

/// GT2 pitch 2 mm * 20 teeth / (2 pi) = 6.37 mm; assumed 6.4 mm.
const double pulleyRadiusMeters = 0.0064;
const double maximumDriveForceNewtons =
    motorTorqueNewtonMeters / pulleyRadiusMeters;

/// Stepper pull-out torque falls to zero at this speed (rig target speed).
const double maximumCartSpeedMetersPerSecond = 1.5;

/// Firmware cap on the commanded force (assumed): the driver current setting.
const double commandedForceLimitNewtons = 30;

// --- Rail ends: limit switches with rubber bumpers ---

const double limitSwitchPositionMeters = railHalfTravelMeters;

// --- Sensing ---

/// Rod encoder: 600 P/R, quadrature x4.
const int encoderCountsPerRevolution = 600 * 4;

/// Low-pass time constant of the angular-velocity estimate (assumed firmware filter).
const double angularVelocityFilterSeconds = 0.01;

// --- State observer (stabilize mode): Kalman filter on the linear model ---

/// Measurement noise: stepper position count is almost exact; the encoder step is 0.15 degrees
/// (0.00076 rad rms of quantisation), and the angle sigma is inflated above that so the filter smooths the steps.
const double observerPositionNoiseMeters = 0.00002;
const double observerAngleNoiseRadians = 0.004;

/// Per-step process noise variance for position, velocity, angle, angular velocity and the
/// cart force disturbance (friction estimate), tuned in simulation.
const List<double> observerProcessNoise = [1e-12, 2.5e-6, 1e-10, 2.5e-5, 1];

// --- Timing ---

const double integrationStepSeconds = 0.001;
const double telemetryPeriodSeconds = 0.02;

// --- LQR weights (tuned in simulation; state = cart position m, velocity m/s, angle rad, rate rad/s) ---

const double lqrPositionWeight = 600;
const double lqrVelocityWeight = 30;
const double lqrAngleWeight = 80;
const double lqrAngularVelocityWeight = 4;
const double lqrForceWeight = 0.02;

// --- Stabilize mode ---

const double targetRampNormalizedPerSecond = 0.8;

/// Largest change of the commanded force per second (driver current ramp).
const double forceSlewNewtonsPerSecond = 1500;

const double rodFallAngleDegrees = 40;
const double holdUprightMaxAngleDegrees = 15;

// --- Swing-up (energy shaping, tuned in simulation) ---

const double catchAngleDegrees = 8;

/// Catch when the rod energy is within this fraction of the hanging-to-upright energy gap.
const double catchEnergyBandRatio = 0.15;
const double swingEnergyGain = 8;

/// The pump aims at this fraction of the energy gap above upright.
const double swingEnergyOvershootRatio = 0.1;
const double swingMaxPumpAccelerationMetersPerSecondSquared = 3.8;
const double swingKickAccelerationMetersPerSecondSquared = 4;
const double swingCentringStiffnessPerSecondSquared = 4;
const double swingCentringDampingPerSecond = 0.3;
const double swingSoftWallStartMeters = 0.2;
const double swingSoftWallStiffnessPerSecondSquared = 100;
const double swingSoftWallDampingPerSecond = 4;
const double swingMaxAccelerationMetersPerSecondSquared = 6.8;
const double swingRestAngularVelocityRadiansPerSecond = 0.15;

/// Cart speed above which swing-up acceleration starts to fade, and the speed it fades to zero at.
const double swingSoftSpeedMetersPerSecond = 0.6;
const double swingMaxSpeedMetersPerSecond = 0.95;

/// A swing-up started from upright may only catch after the rod has been below this angle once.
const double swingCatchArmAngleDegrees = 90;

/// Swing-up from upright first regulates the rod energy to this fraction of the energy gap (0 =
/// upright, -1 = hanging; -0.5 is a swing of 90 degrees from hanging) until the rod has passed
/// the bottom this many times, then pumps toward upright.
const double swingLowEnergyRatio = -0.5;
const int swingLowEnergyBottomCrossings = 4;

/// While the catch is disarmed and the rod is within this angle of upright, the cart is kicked to let it fall.
const double swingFallKickAngleRadians = 0.7;
const double swingFallKickAccelerationMetersPerSecondSquared = 1.5;

// --- Gentle cart positioning (idle jog and the centring phase of hold_upright) ---

/// Limits chosen so a hanging rod swings only a few degrees while the cart moves (about 0.3 m/s, 0.6 m/s^2).
const double gentleMaxSpeedMetersPerSecond = 0.3;
const double gentleMaxAccelerationMetersPerSecondSquared = 0.6;
const double gentleBrakingAccelerationMetersPerSecondSquared = 0.4;
const double gentlePositionGainPerSecond = 3;
const double gentleSpeedGainPerSecond = 10;
const double gentleFrictionFeedForwardMeters = 0.003;

/// Centring is done at |x| < 5 mm with a small cart speed and a mostly settled hanging rod.
const double centringDoneDistanceMeters = 0.005;
const double centringDoneSpeedMetersPerSecond = 0.02;
const double centringSettledAngleRadians = 0.1;
const double centringSettledAngularVelocityRadiansPerSecond = 0.5;

/// Swing-up starts anyway after the cart has sat centred this long.
const double centringSettleTimeoutSeconds = 5;
