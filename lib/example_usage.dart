import 'dart:async';
import 'package:flutter/material.dart';
import 'app_lifecycle_manager.dart';

// ─────────────────────────────────────────────────────────────────────────────
// EXAMPLE 1 — Analytics service
//
// Use-case from the LinkedIn post:
// "Instead of logging 'app_open' when the widget builds, log it when the app
//  truly enters resumed — that gives you far more accurate session data."
// ─────────────────────────────────────────────────────────────────────────────

class AnalyticsService implements AppLifecycleListener {
  AnalyticsService() {
    // Self-registers so you don't need to wire this up anywhere else.
    AppLifecycleManager.instance.addListener(this);
    debugPrint('[AnalyticsService] registered.');
  }

  void dispose() {
    AppLifecycleManager.instance.removeListener(this);
  }

  @override
  void onResumed() {
    // Fired when the user truly returns to the app — more accurate than initState.
    _track('session_resumed');
  }

  @override
  void onPaused() {
    _track('session_paused');
  }

  @override
  void onInactive() {
    // Incoming call overlay, notification shade, etc.
    // Log if you need it; usually you don't want to end a session here.
  }

  void _track(String event) {
    // Replace with your real analytics SDK call, e.g.:
    // FirebaseAnalytics.instance.logEvent(name: event);
    debugPrint('[Analytics] Event tracked: $event');
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// EXAMPLE 2 — Pausable stream resource
//
// Use-case: "Any timers / streams / animations should pause in the background
//            instead of wasting resources for nothing."
// ─────────────────────────────────────────────────────────────────────────────

/// Wraps a [StreamController] so it automatically stops emitting events
/// while the app is in the background.
class ManagedStreamController<T> implements PausableResource {
  ManagedStreamController() {
    AppLifecycleManager.instance.registerResource(this);
  }

  final StreamController<T> _controller = StreamController<T>.broadcast();
  bool _isPaused = false;

  Stream<T> get stream => _controller.stream;
  bool get isPaused => _isPaused;

  /// Add an event only if the app is in the foreground.
  void add(T event) {
    if (!_isPaused && !_controller.isClosed) {
      _controller.add(event);
    }
  }

  @override
  void pauseResource() {
    _isPaused = true;
    debugPrint('[ManagedStreamController] paused — events will be dropped.');
  }

  @override
  void resumeResource() {
    _isPaused = false;
    debugPrint('[ManagedStreamController] resumed — events will flow again.');
  }

  void dispose() {
    AppLifecycleManager.instance.unregisterResource(this);
    _controller.close();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// EXAMPLE 3 — Home screen widget
//
// Use-cases demonstrated:
//   • Security  — show lock screen after autoLockDuration (like Instapay)
//   • Data      — save form state when paused, restore on resume
//   • Analytics — refresh feed only on true resume, not on every build
// ─────────────────────────────────────────────────────────────────────────────

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    implements AppLifecycleListener {
  // ── Local state ────────────────────────────────────────────────────────────
  bool _isLocked = false;
  String _statusMessage = 'App is active and in the foreground.';
  final List<String> _eventLog = [];

  // ── Lifecycle wiring ───────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    AppLifecycleManager.instance.addListener(this);
  }

  @override
  void dispose() {
    AppLifecycleManager.instance.removeListener(this);
    super.dispose();
  }

  // ── AppLifecycleListener callbacks ─────────────────────────────────────────

  @override
  void onResumed() {
    // ✅ Analytics: user genuinely returned → accurate session data
    // ✅ Data: restore any saved draft/scroll position
    _addEvent('resumed — UI refreshed, feed reloaded');
    setState(() {
      _isLocked = false;
      _statusMessage = 'App resumed — data refreshed ✅';
    });
  }

  @override
  void onPaused() {
    // ✅ Data: save form / scroll state immediately
    _addEvent('paused — state saved to local storage');
    setState(() {
      _statusMessage = 'App in background — state saved ⏸';
    });
  }

  @override
  void onInactive() {
    // ✅ Security: could blur sensitive content here
    _addEvent('inactive — app lost focus (call / notification?)');
    setState(() {
      _statusMessage = 'App inactive — focus lost ⚠️';
    });
  }

  @override
  void onRequireAuth() {
    // ✅ Security: same pattern as Instapay / banking apps
    _addEvent('require auth — too long in background, lock triggered 🔒');
    setState(() {
      _isLocked = true;
    });
  }

  void _addEvent(String event) {
    setState(() {
      _eventLog.insert(0, '${_timestamp()} → $event');
      if (_eventLog.length > 20) _eventLog.removeLast();
    });
  }

  String _timestamp() {
    final now = DateTime.now();
    return '${_pad(now.hour)}:${_pad(now.minute)}:${_pad(now.second)}';
  }

  String _pad(int n) => n.toString().padLeft(2, '0');

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_isLocked) {
      return _LockScreen(onUnlock: () => setState(() => _isLocked = false));
    }
    return _HomeContent(
      statusMessage: _statusMessage,
      eventLog: _eventLog,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Supporting widgets
// ─────────────────────────────────────────────────────────────────────────────

class _LockScreen extends StatelessWidget {
  const _LockScreen({required this.onUnlock});
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.indigo.shade900,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline, size: 72, color: Colors.white),
            const SizedBox(height: 24),
            Text(
              'Session Locked',
              style: Theme.of(context)
                  .textTheme
                  .headlineMedium
                  ?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 8),
            Text(
              'You were away for too long.',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Colors.white70),
            ),
            const SizedBox(height: 32),
            FilledButton.icon(
              onPressed: onUnlock,
              icon: const Icon(Icons.fingerprint),
              label: const Text('Authenticate'),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeContent extends StatelessWidget {
  const _HomeContent({
    required this.statusMessage,
    required this.eventLog,
  });

  final String statusMessage;
  final List<String> eventLog;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('App Lifecycle Manager'),
        centerTitle: true,
        backgroundColor: theme.colorScheme.primary,
        foregroundColor: theme.colorScheme.onPrimary,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Current status card ──────────────────────────────────────────
            Card(
              color: theme.colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.info_outline,
                        color: theme.colorScheme.onPrimaryContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        statusMessage,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // ── Tips card ────────────────────────────────────────────────────
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('What this demo covers',
                        style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    const _Tip(
                      icon: Icons.analytics_outlined,
                      text: 'Analytics — log session_resumed on true foreground',
                    ),
                    const _Tip(
                      icon: Icons.save_outlined,
                      text: 'Data — save state on paused, restore on resumed',
                    ),
                    const _Tip(
                      icon: Icons.lock_outline,
                      text:
                          'Security — auto-lock after 2 min in background (like Instapay)',
                    ),
                    const _Tip(
                      icon: Icons.pause_circle_outline,
                      text:
                          'Performance — streams/timers pause in BG automatically',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // ── Event log ────────────────────────────────────────────────────
            Text('Event log', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Expanded(
              child: eventLog.isEmpty
                  ? Center(
                      child: Text(
                        'Background the app to see lifecycle events here.',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.outline),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.separated(
                      itemCount: eventLog.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          eventLog[i],
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
              child:
                  Text(text, style: Theme.of(context).textTheme.bodySmall)),
        ],
      ),
    );
  }
}
