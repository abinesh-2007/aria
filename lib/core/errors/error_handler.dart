import 'package:flutter/foundation.dart';
import '../logging/app_logger.dart';

/// Centralized error handling service that traps Flutter framework errors
/// and platform asynchronous exceptions.
class GlobalErrorHandler {
  GlobalErrorHandler._();

  static void initialize() {
    // Intercept framework-level errors (widget building, layout, rendering)
    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      AppLogger.e(
        'Flutter framework error: ${details.exceptionAsString()}',
        tag: 'FlutterError',
        error: details.exception,
        stackTrace: details.stack,
      );
    };

    // Intercept unhandled asynchronous errors from the platform/dart isolate
    PlatformDispatcher.instance.onError =
        (Object error, StackTrace stackTrace) {
          AppLogger.fatal(
            'Unhandled platform isolate exception: $error',
            tag: 'PlatformDispatcher',
            error: error,
            stackTrace: stackTrace,
          );
          return true; // Indicates error has been handled
        };

    AppLogger.i(
      'Global error handler initialized successfully.',
      tag: 'Bootstrap',
    );
  }
}
