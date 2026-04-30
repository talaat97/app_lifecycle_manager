import 'package:flutter/material.dart';
import 'app_lifecycle_manager.dart';
import 'example_usage.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Bootstrap — initialize the manager once, then run the app.
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  // Must be called before any Flutter binding is used.
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize the manager once. Every subsequent call is a safe no-op.
  AppLifecycleManager.instance.initialize(
    config: const AppLifecycleConfig(
      autoLockDuration: Duration(minutes: 2), // require auth after 2 min in BG
      enableLogging: true, // set to false in production
    ),
  );

  // Register app-wide services — they self-register with the manager.
  AnalyticsService();

  runApp(const MyApp());
}

// ─────────────────────────────────────────────────────────────────────────────
// Root widget
// ─────────────────────────────────────────────────────────────────────────────

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'App Lifecycle Manager',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}
