/// Base exception class for AI Companion application errors.
sealed class AppException implements Exception {
  final String message;
  final String? code;
  final Object? cause;

  const AppException(this.message, {this.code, this.cause});

  @override
  String toString() {
    final buffer = StringBuffer(runtimeType.toString())
      ..write(': ')
      ..write(message);
    if (code != null) buffer.write(' (code: $code)');
    if (cause != null) buffer.write(' [caused by: $cause]');
    return buffer.toString();
  }
}

/// Generic initialization or bootstrap failures.
class InitializationException extends AppException {
  const InitializationException(super.message, {super.code, super.cause});
}

/// Hardware and robot communication failures (BLE, Wi-Fi, serial, servos).
class RobotHardwareException extends AppException {
  const RobotHardwareException(super.message, {super.code, super.cause});
}

/// On-device AI inference failures (Gemma, NNAPI, model load).
class AIInferenceException extends AppException {
  const AIInferenceException(super.message, {super.code, super.cause});
}

/// Local memory, database, or cache errors.
class StorageException extends AppException {
  const StorageException(super.message, {super.code, super.cause});
}

/// Network, cloud sync, or external API failures.
class NetworkException extends AppException {
  const NetworkException(super.message, {super.code, super.cause});
}
