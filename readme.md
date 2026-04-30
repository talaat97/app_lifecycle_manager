# Flutter App Lifecycle Manager

A production-ready, singleton-based lifecycle manager for Flutter.  
Built around `WidgetsBindingObserver` — no packages required.

---

## Why does this exist?

Flutter's built-in `WidgetsBindingObserver` is powerful, but using it naively leads to:

- **Boilerplate scattered** across every screen that needs lifecycle events
- **No coordination** between services (analytics, auth, streams) — each widget registers its own separate observer
- **Hard-to-trace bugs** when multiple observers fire independently in undefined order

`AppLifecycleManager` centralises everything in one singleton that fans out lifecycle events to any number of registered listeners and automatically pauses/resumes registered resources.

---

## Project structure

```
lib/
├── app_lifecycle_manager.dart   ← The manager: contracts + config + singleton
├── example_usage.dart           ← Full working examples (analytics, stream, security, data)
└── main.dart                    ← Bootstrap: initialize once, then runApp
```

---

## File breakdown

### `app_lifecycle_manager.dart` — The core

Contains three things only:

| Class | Role |
|---|---|
| `AppLifecycleListener` | Abstract interface — implement to react to lifecycle changes |
| `PausableResource` | Abstract interface — implement to auto-pause resources in the background |
| `AppLifecycleConfig` | Immutable config value object (lock duration, logging toggle) |
| `AppLifecycleManager` | The singleton observer that fans out all events |

### `main.dart` — Bootstrap

```dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  AppLifecycleManager.instance.initialize(
    config: const AppLifecycleConfig(
      autoLockDuration: Duration(minutes: 2),
      enableLogging: true, // → false in production
    ),
  );

  AnalyticsService(); // self-registers with the manager

  runApp(const MyApp());
}
```

Call `initialize` **once**. Every subsequent call is a safe no-op.

### `example_usage.dart` — Four real-world patterns

---

## The four use-cases (from the post)

### 1. Analytics

> Log `session_resumed` when the app **truly** enters the foreground — not when a widget builds.

```dart
class AnalyticsService implements AppLifecycleListener {
  AnalyticsService() {
    AppLifecycleManager.instance.addListener(this);
  }

  @override
  void onResumed() => _track('session_resumed'); // ✅ accurate

  @override
  void onPaused() => _track('session_paused');
}
```

`onResumed` fires only when the user **comes back** to the app — not on every hot reload or widget rebuild. This is a fundamentally more accurate signal than hooking into `initState`.

---

### 2. Data — save state on pause, restore on resume

> If the user is filling a form and switches to another app, save their work immediately.

```dart
@override
void onPaused() {
  // Save form data / scroll position to SharedPreferences or Hive
  localStorageService.saveDraft(currentFormData);
}

@override
void onResumed() {
  // Restore — user sees exactly where they left off
  setState(() => formData = localStorageService.loadDraft());
}
```

---

### 3. Security — auto-lock like Instapay / banking apps

> After the app has been in the background for longer than `autoLockDuration`, require auth before granting access.

```dart
@override
void onRequireAuth() {
  // Show biometric / PIN screen
  setState(() => _isLocked = true);
}
```

The lock timer is computed **lazily** — no background timer runs. The elapsed time is checked the moment the app resumes:

```
app paused  →  timestamp recorded
    ↓
[user does other things]
    ↓
app resumed →  elapsed >= autoLockDuration?
                  YES → onRequireAuth() fires first
                  NO  → skipped
               onResumed() always fires after
```

---

### 4. Performance — pause streams and timers in the background

> Stop wasting resources while the app isn't visible.

```dart
class ManagedStreamController<T> implements PausableResource {
  ManagedStreamController() {
    AppLifecycleManager.instance.registerResource(this);
  }

  bool _isPaused = false;

  void add(T event) {
    if (!_isPaused) _controller.add(event); // dropped silently in BG
  }

  @override
  void pauseResource()  => _isPaused = true;

  @override
  void resumeResource() => _isPaused = false;
}
```

All registered resources are paused/resumed **automatically** — you don't touch them individually.

---

## API reference

### `AppLifecycleManager`

| Method | Description |
|---|---|
| `initialize({AppLifecycleConfig})` | Register with `WidgetsBinding`. Call once in `main`. |
| `dispose()` | Remove observer and clear all listeners/resources. |
| `addListener(listener)` | Subscribe to lifecycle callbacks. Duplicate-safe. |
| `removeListener(listener)` | Unsubscribe. Call in `dispose`. |
| `registerResource(resource)` | Auto-pause/resume this resource. Duplicate-safe. |
| `unregisterResource(resource)` | Stop managing this resource. |
| `currentState` | The last known `AppLifecycleState?`. |

### `AppLifecycleConfig`

| Property | Type | Default | Description |
|---|---|---|---|
| `autoLockDuration` | `Duration` | `2 minutes` | Elapsed pause time that triggers `onRequireAuth`. |
| `enableLogging` | `bool` | `false` | Print transitions to the debug console. |

### `AppLifecycleListener` callbacks

| Callback | When it fires |
|---|---|
| `onResumed()` | App enters foreground and is fully interactive. |
| `onPaused()` | App moves to background. |
| `onInactive()` | App loses focus (call overlay, notification shade, etc.). |
| `onRequireAuth()` | App resumes after `autoLockDuration` has elapsed. |

All callbacks have empty default implementations — **override only what you need**.

---

## How to wire up a `StatefulWidget`

```dart
class MyScreen extends StatefulWidget { ... }

class _MyScreenState extends State<MyScreen> implements AppLifecycleListener {

  @override
  void initState() {
    super.initState();
    AppLifecycleManager.instance.addListener(this); // ← register
  }

  @override
  void dispose() {
    AppLifecycleManager.instance.removeListener(this); // ← always clean up
    super.dispose();
  }

  @override
  void onResumed() { /* refresh UI */ }

  @override
  void onPaused() { /* save state */ }

  @override
  void onRequireAuth() { /* show lock screen */ }
}
```

The three steps are always the same:
1. `addListener(this)` in `initState`
2. Override the callbacks you need
3. `removeListener(this)` in `dispose`

---

## Design decisions

**Singleton over `InheritedWidget`**  
Lifecycle management is an app-wide concern, not a widget subtree concern. A singleton is accessible from pure Dart services with no `BuildContext` required — ideal for analytics services, auth managers, and stream controllers that live outside the widget tree.

**Observer list over a single callback**  
Accepting one `onResumed` closure on `initialize` would couple the manager to a single consumer. The listener list lets any number of independent services and widgets subscribe without coordinating with each other.

**`List.of(...)` when iterating listeners**  
A listener can remove itself mid-callback (e.g. a widget that disposes during a transition). Iterating over a snapshot copy prevents `ConcurrentModificationError`.

**`PausableResource` as a separate contract**  
Pausing a stream is a different concern from reacting to a state change. Keeping them in separate interfaces lets a class implement one, both, or neither — no forced coupling.

**Lazy auth check — no background timers**  
The elapsed time since last pause is computed the instant the app resumes. There is no `Timer` running in the background consuming resources.

---

## Integration with Bloc / Riverpod / GetX

The manager has **zero dependency** on any state management library. Use it from a Cubit, Notifier, or plain service class exactly as shown in the analytics example — call `addListener(this)` in the constructor and `removeListener(this)` in `dispose` / `close`.

---

## Compatibility

| Flutter | Dart | Platforms |
|---|---|---|
| 3.10+ | 3.0+ | Android · iOS · macOS · Linux · Windows · Web |

`AppLifecycleState.hidden` (Flutter 3.13+) is handled gracefully. Older versions without this state compile without changes.

---

## No external packages

This is pure Flutter — `dart:async` and `package:flutter/widgets.dart` only.  
Copy `app_lifecycle_manager.dart` into your project and import it where needed.

---

## License

MIT
