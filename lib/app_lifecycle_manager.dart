import 'dart:async';
import 'package:flutter/widgets.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SECTION 1 — Contracts (abstract interfaces)
// ─────────────────────────────────────────────────────────────────────────────

/// Implement this in any class that needs to react to app lifecycle changes.
///
/// Register via [AppLifecycleManager.addListener].
/// All callbacks have empty default implementations — override only what you need.
abstract class AppLifecycleListener {
  /// App enters the foreground and is fully interactive.
  void onResumed() {}

  /// App moves to the background (e.g. user pressed Home).
  void onPaused() {}

  /// App loses focus but is still visible (e.g. incoming call overlay,
  /// notification shade pulled down).
  void onInactive() {}

  /// Fired on resume when the app was paused for longer than
  /// [AppLifecycleConfig.autoLockDuration].
  /// Use this to show a PIN / biometric prompt before granting access.
  void onRequireAuth() {}
}

/// Implement this for any resource that should be paused in the background
/// and resumed when the app returns to the foreground.
///
/// Examples: stream subscriptions, periodic timers, animation controllers.
abstract class PausableResource {
  void pauseResource();
  void resumeResource();
}

// ─────────────────────────────────────────────────────────────────────────────
// SECTION 2 — Configuration value object
// ─────────────────────────────────────────────────────────────────────────────

/// Immutable configuration for [AppLifecycleManager].
/// Pass this to [AppLifecycleManager.initialize] at app startup.
class AppLifecycleConfig {
  const AppLifecycleConfig({
    this.autoLockDuration = const Duration(minutes: 2),
    this.enableLogging = false,
  });

  /// If the app was paused for longer than this duration,
  /// [AppLifecycleListener.onRequireAuth] is fired on the next resume.
  final Duration autoLockDuration;

  /// When true, lifecycle transitions are printed to the debug console.
  /// Set to false in production builds.
  final bool enableLogging;
}

// ─────────────────────────────────────────────────────────────────────────────
// SECTION 3 — Core manager
// ─────────────────────────────────────────────────────────────────────────────

/// Singleton that observes Flutter's app-lifecycle and fans out events to
/// every registered [AppLifecycleListener] and [PausableResource].
///
/// ── Setup ─────────────────────────────────────────────────────────────────
/// Call [initialize] once in `main()` before [runApp]:
///
/// ```dart
/// void main() {
///   WidgetsFlutterBinding.ensureInitialized();
///   AppLifecycleManager.instance.initialize(
///     config: const AppLifecycleConfig(enableLogging: true),
///   );
///   runApp(const MyApp());
/// }
/// ```
///
/// ── Registering a listener ────────────────────────────────────────────────
/// ```dart
/// AppLifecycleManager.instance.addListener(myService);
/// ```
///
/// ── Registering a pausable resource ──────────────────────────────────────
/// ```dart
/// AppLifecycleManager.instance.registerResource(myStreamWrapper);
/// ```
class AppLifecycleManager with WidgetsBindingObserver {
  AppLifecycleManager._();

  /// The single shared instance. Access this from anywhere in the app.
  static final AppLifecycleManager instance = AppLifecycleManager._();

  // ── Internal state ────────────────────────────────────────────────────────

  AppLifecycleConfig _config = const AppLifecycleConfig();
  AppLifecycleState? _currentState;
  DateTime? _lastPausedAt;
  bool _isInitialized = false;

  final List<AppLifecycleListener> _listeners = [];
  final List<PausableResource> _resources = [];

  // ── Public API ────────────────────────────────────────────────────────────

  /// The last known lifecycle state. `null` until the first transition fires.
  AppLifecycleState? get currentState => _currentState;

  /// Register the observer with Flutter's binding.
  /// Call once in `main()`. Subsequent calls are safe no-ops.
  void initialize({AppLifecycleConfig config = const AppLifecycleConfig()}) {
    if (_isInitialized) return;
    _config = config;
    WidgetsBinding.instance.addObserver(this);
    _isInitialized = true;
    _log('AppLifecycleManager initialized.');
  }

  /// Remove the observer and clear all listeners and resources.
  /// Only needed if you tear down the entire app explicitly.
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _listeners.clear();
    _resources.clear();
    _isInitialized = false;
    _log('AppLifecycleManager disposed.');
  }

  /// Subscribe [listener] to lifecycle callbacks.
  /// Registering the same instance twice is a safe no-op.
  void addListener(AppLifecycleListener listener) {
    if (!_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  /// Unsubscribe [listener]. Always call this in the widget/service `dispose`.
  void removeListener(AppLifecycleListener listener) {
    _listeners.remove(listener);
  }

  /// Register [resource] for automatic pause/resume with the app lifecycle.
  /// Registering the same instance twice is a safe no-op.
  void registerResource(PausableResource resource) {
    if (!_resources.contains(resource)) {
      _resources.add(resource);
    }
  }

  /// Stop managing [resource].
  void unregisterResource(PausableResource resource) {
    _resources.remove(resource);
  }

  // ── WidgetsBindingObserver ────────────────────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == _currentState) return; // guard against duplicate events
    _log('Lifecycle → $state');
    _currentState = state;

    switch (state) {
      case AppLifecycleState.resumed:
        _handleResumed();
      case AppLifecycleState.paused:
        _handlePaused();
      case AppLifecycleState.inactive:
        _handleInactive();
      case AppLifecycleState.detached:
        _log('App detached — no callback dispatched.');
      case AppLifecycleState.hidden:
        // Flutter 3.13+: treated the same as paused on most platforms.
        _log('App hidden — no callback dispatched.');
    }
  }

  // ── Private handlers ──────────────────────────────────────────────────────

  void _handleResumed() {
    _resumeResources();

    if (_shouldRequireAuth()) {
      _log('Auto-lock triggered — dispatching onRequireAuth.');
      for (final l in List.of(_listeners)) {
        l.onRequireAuth();
      }
    }

    // onResumed always fires after the optional auth check.
    for (final l in List.of(_listeners)) {
      l.onResumed();
    }

    _lastPausedAt = null; // reset so next resume is treated as fresh
  }

  void _handlePaused() {
    _lastPausedAt = DateTime.now();
    _pauseResources();
    for (final l in List.of(_listeners)) {
      l.onPaused();
    }
  }

  void _handleInactive() {
    for (final l in List.of(_listeners)) {
      l.onInactive();
    }
  }

  bool _shouldRequireAuth() {
    if (_lastPausedAt == null) return false;
    final elapsed = DateTime.now().difference(_lastPausedAt!);
    return elapsed >= _config.autoLockDuration;
  }

  void _pauseResources() {
    for (final r in List.of(_resources)) {
      r.pauseResource();
    }
    _log('${_resources.length} resource(s) paused.');
  }

  void _resumeResources() {
    for (final r in List.of(_resources)) {
      r.resumeResource();
    }
    _log('${_resources.length} resource(s) resumed.');
  }

  void _log(String message) {
    if (_config.enableLogging) {
      // ignore: avoid_print
      print('[AppLifecycleManager] $message');
    }
  }
}
