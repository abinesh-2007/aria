/// Connection medium for robot communication.
enum RobotConnectionType { bluetoothLe, wifi, usbSerial }

/// Abstract contract for robot communication service.
/// Concrete BLE / Wi-Fi implementations will be added in future robot integration phases.
abstract class RobotCommunicationService {
  /// Stream of connection state changes.
  Stream<bool> get isConnectedStream;

  /// Whether currently connected to physical companion hardware.
  bool get isConnected;

  /// Connect to the robot hardware via specified medium.
  Future<void> connect({
    required String deviceAddress,
    required RobotConnectionType type,
  });

  /// Disconnect from the robot hardware.
  Future<void> disconnect();

  /// Send motor, servo, or telemetry commands to the companion robot.
  Future<void> sendCommand(List<int> commandBytes);

  /// Stream of telemetry/sensor bytes received from robot hardware.
  Stream<List<int>> get telemetryStream;
}
