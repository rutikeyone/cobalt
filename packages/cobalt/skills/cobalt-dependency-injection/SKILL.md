---
name: cobalt-dependency-injection
description: Use when the user is working with the cobalt package, or cobalt_flutter, cobalt_generator or cobalt_test, to register dependencies in scopes, start an app with async services, close what a scope built, generate the graph from annotations, or test with overrides. Covers Manual Mode and Code-Gen Mode, lifetimes, the scope tree, @CobaltInit and dependsOn, cobaltTestRoot, CobaltOverride, expectGraphResolves and the common errors.
---

# Cobalt dependency injection

Cobalt is a dependency injection container for Dart and Flutter. Scopes form a tree, each scope
closes what it built, async singletons start in dependency order, and tests replace any
registration with an override. There is no global container: a scope is passed, injected, or read
from the widget tree.

## When to use Cobalt

- State belongs to a session, a flow or a screen, and has to be closed when that ends.
- Several services must start before the first frame, and some of them need others.
- A missing dependency should fail the build (`cobalt_generator`), or a test
  (`expectGraphResolves`), not a user.
- Tests swap one dependency without a global, and run in parallel.

Do not add Cobalt when everything lives as long as the app and a few constructors in `main` do the
job, or when the app already keeps its dependencies in riverpod providers.

## Guidelines

### Packages

- `cobalt` is the runtime and re-exports the annotations: `import 'package:cobalt/cobalt.dart';`.
- `cobalt_flutter` adds `CobaltAppScope`, `CobaltScopeWidget` and `context.cobalt<T>()`.
- Dev dependencies: `cobalt_generator` with `build_runner` for Code-Gen Mode, `cobalt_test`
  (and `cobalt_test_flutter` for widget tests), and `cobalt_lint` as an analyzer plugin:

  ```yaml
  # analysis_options.yaml
  plugins:
    cobalt_lint: ^1.10.0
  ```

- Keep every `cobalt*` package on the same version. They are released together.

### Two modes, one runtime

- **Manual Mode**: write a `CobaltScopeBuilder` and a factory object per type. Plain Dart, no
  build step.
- **Code-Gen Mode**: annotate classes, run `dart run build_runner build`, commit
  `lib/cobalt.g.dart`. The build fails when the graph has a gap, a cycle or a duplicate.
- Both produce the same registrations, so a hand-written `CobaltScopeBuilder` works next to the
  generated ones. One `@CobaltScopeRoot` per package.

### Factories and builders

- A factory is an object that implements `CobaltFactory<T>` (or `CobaltAsyncFactory<T>`), not a
  closure. Make it `const` when it holds no configuration. It must not capture the graph.
- Resolve dependencies inside `create`, from the `CobaltResolver` it is handed.
- A builder only registers. Do not call `get` inside `build`: the graph is still being described.
- Order does not matter for lazy registrations. An eager singleton is built at registration, so
  what it resolves must be registered above it.

### Lifetimes

| Call | Built | Held and closed by the scope |
|---|---|---|
| `registerSingleton<T>(value)` | already, by you | yes |
| `registerEagerSingleton<T>(factory)` | at registration | yes |
| `registerLazySingleton<T>(factory)` | on the first `get` | yes |
| `registerAsyncSingleton<T>(factory)` | during `init()`, in dependency order | yes |
| `registerLazyAsyncSingleton<T>(factory)` | on the first `getAsync` | yes |
| `registerTransient<T>(factory)` | on every `get` | no |
| `registerAsyncTransient<T>(factory)` | on every `getAsync` | no |
| `registerParamFactory<T, P>(factory)` | on every `getWithParam` | no |
| `registerAsyncParamFactory<T, P>(factory)` | on every `getAsyncWithParam` | no |

- Prefer `registerLazySingleton`; it is the default in Code-Gen Mode (`@cobaltInject`).
- `name:` makes a second registration of one type legal: `get<Logger>(name: 'audit')`.
- Register the same key twice in one scope and it throws. Replace a registration with an override
  instead.
- Read with `get`, `getOrNull`, `getAll`, `getWithParam`, `getAsync`, `getAsyncWithParam`.
  An async transient or a lazy async singleton is read only with `getAsync`.

### Closing

- A scope closes what it holds in reverse order of creation, on `await scope.dispose()`.
- A class is closed when it implements `Disposable` (`void dispose()`) or `AsyncDisposable`
  (`Future<void> dispose()`). For a type you do not own, pass `dispose:` to the registration, or
  `@CobaltInject(dispose: closeClient)`.
- Transients are not held, so the scope never closes them.
- A `ChangeNotifier` needs `implements Disposable`; a bloc or cubit needs `with CobaltBloc` from
  `cobalt_bloc`. Without it, it is built and never closed.

### The scope tree

- Resolution walks up: this scope, its parent, and so on to the root. Never down.
- `push(name)` creates a child; `open(name, builder)` pushes, runs the builder and awaits
  `init()`, and disposes the child if any of that throws.
- Disposing a scope disposes its children first.
- `CobaltScopeHolder(root)` holds one session at a time: `open` closes the previous one, `close`
  closes the current one, and calls run in order.
- In Flutter, `CobaltAppScope` owns the root, and `CobaltScopeWidget(builder: ..., child: ...)`
  owns a scope for as long as the widget is mounted. A scope from `open` is not in the widget
  tree: publish it with `CobaltScopeProvider` or `CobaltHeldScope`.
- A factory runs on the scope that owns its own registration. A child that registers a double does
  not change what a parent's factory receives. Override where the key is owned.

### Startup: bootstrap steps and `@CobaltInit`

- Phase 0, `CobaltBootstrapStep` (or `@CobaltBootstrap`): runs in order before the container
  exists and injects nothing.
- Phase 1, async singletons: `init()` builds them level by level; independent ones run together.
  `CobaltApplication.start` and `startCobalt()` return when both phases are done, so there is no
  `allReady()`.
- `dependsOn` is an ordering edge, not an injection. In Manual Mode it is a set of keys:
  `dependsOn: {CobaltKey(Database)}`. You still resolve the dependency inside `create`.
- In Code-Gen Mode an `@CobaltInit` class waits for what its constructor takes: an unnamed,
  non-nullable parameter on an async singleton of the same scope is added to `dependsOn` for you.
  Write `@CobaltInit(dependsOn: [Database])` by hand only for a nullable parameter, a `@Named`
  parameter, a dependency that is async in only some environments, `@injected` fields, or an order
  with no injection behind it.
- Register async singletons before `init()` runs. To add one later, push a child scope, register it
  there and `await child.init()`.
- Pass `initTimeout:` to fail with `CobaltInitTimeoutError` instead of hanging on a splash screen.

### Tests

- `cobaltTestScope(root: ..., overrides: [...])` starts the real graph and disposes it when the test
  ends. `cobaltTestRoot()` is a bare root for unit tests that register a few things directly.
- Always name the type argument of an override: `CobaltOverride<Clock>.value(FakeClock())`.
  Without it Dart infers `Object` or the fake's own type, and the scope throws
  `CobaltOverrideError`.
- Override forms: `.value` for a built object, `.lazy` and `.transient` for a factory,
  `.asyncSingleton`, `.lazyAsync` and `.asyncTransient` for an async factory. In place of a
  dependency that a consumer reads with a synchronous `get` during startup, use `.value` or
  `.asyncSingleton`.
- `expectGraphResolves(scope)` resolves every registration a hand-written graph can see and
  reports every gap at once. It builds everything, so make it the last check on that scope. A
  parameterized registration is listed as unchecked unless you pass a value for it in `params`.
- `scope.ownerOf<T>()`, from `cobalt_test`, says which scope owns a key, before an override in the
  wrong place fails.
- Build the graph in `setUp`, not inside `testWidgets`: its fake-async zone never completes a real
  `Future.delayed`.

### Names to avoid

These names are deprecated and removed in 2.0. Do not write them in new code:

| Deprecated | Use |
|---|---|
| `registerFactory`, `registerAsyncFactory` | `registerTransient`, `registerAsyncTransient` |
| `debugResolve`, `debugResolveAsync`, `debugResolveWithParamAsync` | `resolveKey`, `resolveKeyAsync`, `resolveKeyWithParamAsync` |
| `debugResolveWithParam` | `await resolveKeyWithParamAsync(...)` |
| `debugKindOf`, `debugDecoratorsOf`, `debugImplementationOf` | `registrationOf(key)?.kind`, `.decorators`, `.implementation` |
| `debugRegistrationsOf`, `debugAdopted`, `debugHooks`, `debugDescribeTree` | `previewRegistrations`, `adoptedTypes`, `hooks`, `describeTree()` |
| `CobaltScopedStatefulWidget`, `CobaltScopedState` | `CobaltScopeWidget` around a `StatefulWidget` |
| `cobaltShellRoute(...)` | `CobaltShellRoute(...)` |
| generated `$CobaltRootScope`, `$startCobalt`, `$cobaltBootstrap`, `$cobaltRootScopeName`, `$XArgs` | `CobaltRoot`, `startCobalt`, `cobaltBootstrapSteps`, `cobaltRootScopeName`, `XArgs` |
| `layeredTopologicalSort`, `CobaltDependenciesOf` | nothing; they are not for applications |
| `CobaltScopedChild`, `CobaltWidgetScopeBuilder`, `CobaltStatefulScopeBuilder`, `CobaltScopedStateChild` | nothing; parts of the scoped widgets |
| `CreatedView`, `EventLogView`, `RecordDetailSheet`, `RegistrationView`, `ScopeTreeView` | `CobaltInspectorScreen` |

When existing code uses them, run `dart fix --apply`: it renames `registerFactory`,
`registerAsyncFactory`, the three `debugResolve*` methods with a replacement, `debugDescribeTree`
and `cobaltShellRoute`. Fix the rest by hand. Update `cobalt_generator` together with `cobalt` and
rebuild, so `cobalt.g.dart` stops using the old names.

### Common errors

Every runtime error ends with a link to its entry in
[TROUBLESHOOTING](https://github.com/rutikeyone/cobalt/blob/main/docs/TROUBLESHOOTING.md).

- [`CobaltNotRegisteredError`](https://github.com/rutikeyone/cobalt/blob/main/docs/TROUBLESHOOTING.md#cobaltnotregisterederror):
  nothing between this scope and the root registers the key. Register it, annotate it and rebuild,
  or resolve from the scope that has it.
- [`CobaltNotReadyError`](https://github.com/rutikeyone/cobalt/blob/main/docs/TROUBLESHOOTING.md#cobaltnotreadyerror):
  an async singleton was read before `init()` built it. Await the start, or add `dependsOn`.
- [`CobaltLazyAsyncError`](https://github.com/rutikeyone/cobalt/blob/main/docs/TROUBLESHOOTING.md#cobaltlazyasyncerror)
  and [`CobaltAsyncTransientError`](https://github.com/rutikeyone/cobalt/blob/main/docs/TROUBLESHOOTING.md#cobaltasynctransienterror):
  `get` on something only `getAsync` builds.
- [`CobaltScopeStateError`](https://github.com/rutikeyone/cobalt/blob/main/docs/TROUBLESHOOTING.md#cobaltscopestateerror):
  an async registration after `init()` started, or a scope used after `dispose()`.
- [`CobaltOverrideError`](https://github.com/rutikeyone/cobalt/blob/main/docs/TROUBLESHOOTING.md#cobaltoverrideerror):
  an override without a type argument, or on a scope that does not own the key.
- [`CobaltCycleError`](https://github.com/rutikeyone/cobalt/blob/main/docs/TROUBLESHOOTING.md#cobaltcycleerror):
  move what both sides need into a third class.
- [`CobaltNoScopeError`](https://github.com/rutikeyone/cobalt/blob/main/docs/TROUBLESHOOTING.md#cobaltnoscopeerror):
  `context.cobalt<T>()` with no scope above the widget. Put `CobaltAppScope` in
  `MaterialApp.builder`.

Every Cobalt error is a `CobaltError`, which extends `StateError`. `CobaltBootstrapError`,
`CobaltInitTimeoutError`, `CobaltWarmUpError` and `CobaltDisposeError` come from the environment
and also implement `Exception`. Catch them by their own type.

## Examples

### Manual Mode

```dart
import 'package:cobalt/cobalt.dart';

class Clock {
  DateTime now() => DateTime.now();
}

class Greeter {
  Greeter(this.clock);

  final Clock clock;

  String greet(String name) =>
      clock.now().hour < 12 ? 'Good morning, $name!' : 'Hello, $name!';
}

class ClockFactory implements CobaltFactory<Clock> {
  const ClockFactory();

  @override
  Clock create(CobaltResolver resolver) => Clock();
}

class GreeterFactory implements CobaltFactory<Greeter> {
  const GreeterFactory();

  @override
  Greeter create(CobaltResolver resolver) => Greeter(resolver.get<Clock>());
}

class AppScope implements CobaltScopeBuilder {
  const AppScope();

  @override
  void build(CobaltScope scope) => scope
    ..registerLazySingleton<Clock>(const ClockFactory())
    ..registerTransient<Greeter>(const GreeterFactory());
}

Future<void> main() async {
  final app = await CobaltApplication.start(root: const AppScope(), rootName: 'app');
  print(app.get<Greeter>().greet('Cobalt'));
  await app.dispose();
}
```

### An async singleton with an ordering edge

```dart
class DatabaseFactory implements CobaltAsyncFactory<Database> {
  const DatabaseFactory();

  @override
  Future<Database> create(CobaltResolver resolver) async {
    final database = Database(resolver.get<Config>());
    await database.open();
    return database;
  }
}

scope
  ..registerAsyncSingleton<Database>(const DatabaseFactory())
  ..registerAsyncSingleton<SearchIndex>(
    const SearchIndexFactory(),
    dependsOn: {CobaltKey(Database)},
  );
```

### Code-Gen Mode

```dart
import 'package:cobalt/cobalt.dart';

@CobaltScopeRoot(name: 'app')
class AppScope {
  const AppScope();
}

@cobaltInject
class Config {
  Config();
}

@cobaltInit
class Database implements AsyncInitializable, AsyncDisposable {
  Database(this.config);

  final Config config;

  @override
  Future<void> init() async {}

  @override
  Future<void> dispose() async {}
}

@cobaltInit
class SearchIndex implements AsyncInitializable {
  SearchIndex(this.database);

  final Database database;

  @override
  Future<void> init() async {}
}

abstract interface class ApiClient {}

@CobaltInject(exposeAs: ApiClient)
class LiveApiClient implements ApiClient {
  LiveApiClient(this.config);

  final Config config;
}
```

`SearchIndex` waits for `Database` without `dependsOn`, because its constructor takes it. Then:

```bash
dart run build_runner build
```

```dart
final app = await startCobalt();
```

### A session scope

```dart
@CobaltChildScope()
class Session {
  const Session(this.user);

  final User user;
}

@CobaltInject(scope: Session)
class Draft {
  Draft(this.user, this.notes);

  final User user;
  final NoteRepository notes;
}

class SessionManager {
  SessionManager(CobaltScope root) : _session = CobaltScopeHolder(root);

  final CobaltScopeHolder _session;

  CobaltScope? get scope => _session.current;

  Future<void> signIn(User user) => _session.open('session:${user.id}', SessionScope(user));

  Future<void> signOut() => _session.close();
}
```

The generator writes `SessionScope` from the `Session` marker. Signing out disposes `Draft` and
everything else the session built.

### Flutter

```dart
void main() => runApp(
  MaterialApp(
    builder: CobaltAppScope.builder(
      root: const CobaltRoot(),
      bootstrap: const CobaltRoot().bootstrap,
      loading: const Scaffold(body: Center(child: CircularProgressIndicator())),
      errorBuilder: (context, error, retry) => StartupFailed(error: error, retry: retry),
    ),
    home: const HomeScreen(),
  ),
);

class EditorScreen extends StatelessWidget {
  const EditorScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const CobaltScopeWidget(builder: EditorScope(), child: EditorBody());
}

class EditorBody extends StatelessWidget {
  const EditorBody({super.key});

  @override
  Widget build(BuildContext context) => Text(context.cobalt<NoteDraft>().text);
}
```

`context.cobalt<T>()` reads from the nearest scope above the widget, so `EditorBody` sees what
`EditorScope` registers and everything above it. The scope is created when `EditorScreen` mounts
and disposed when it unmounts.

### Tests

For the Manual Mode graph above. With the generator, pass `root: const CobaltRoot()`.

```dart
import 'package:cobalt/cobalt.dart';
import 'package:cobalt_test/cobalt_test.dart';
import 'package:test/test.dart';

class FixedClock implements Clock {
  FixedClock(this.time);

  final DateTime time;

  @override
  DateTime now() => time;
}

void main() {
  test('greets in the morning', () async {
    final app = await cobaltTestScope(
      root: const AppScope(),
      overrides: [CobaltOverride<Clock>.value(FixedClock(DateTime(2026, 10, 7, 9)))],
    );

    expect(app.get<Greeter>().greet('Cobalt'), 'Good morning, Cobalt!');
  });

  test('the hand-written graph resolves', () async {
    final app = await cobaltTestScope(root: const AppScope());

    await expectGraphResolves(app);
  });

  test('a unit with one double', () {
    final scope = cobaltTestRoot()
      ..registerSingleton<Clock>(FixedClock(DateTime.utc(2026)))
      ..registerTransient<Greeter>(const GreeterFactory());

    expect(scope.get<Greeter>().greet('Cobalt'), 'Good morning, Cobalt!');
  });
}
```

An async double that still waits for the async singletons it needs:

```dart
CobaltOverride<SearchIndex>.asyncSingleton(
  const FakeSearchIndexFactory(),
  dependsOn: {CobaltKey(Database)},
)
```
