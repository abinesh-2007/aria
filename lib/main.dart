import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/app.dart';
import 'core/errors/error_handler.dart';
import 'core/logging/app_logger.dart';

void main() {
  // Ensure framework services are attached
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize global error monitoring and logging pipeline
  GlobalErrorHandler.initialize();

  AppLogger.i(
    'Initializing AI Companion project foundation...',
    tag: 'Bootstrap',
  );

  // Launch application within Riverpod scope
  runApp(const ProviderScope(child: AICompanionApp()));
}
