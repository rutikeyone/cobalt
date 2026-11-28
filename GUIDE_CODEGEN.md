<p align="center">
  <a href="GUIDE_CODEGEN.md">English</a> · <a href="GUIDE_CODEGEN.ru.md">Русский</a> · <a href="GUIDE_CODEGEN.zh-CN.md">中文</a> · <a href="GUIDE_CODEGEN.ko.md">한국어</a>
</p>

# Code-Gen Mode

Cobalt with the generator: you annotate the classes, `build_runner` writes the container, and the
graph is checked before it builds. What comes out is ordinary Dart that uses nothing but the public
API of `cobalt` — you can read it, and everything in it could have been written by hand.

That is the project's standing invariant, and it has a practical consequence you will use: the
generated container is a `CobaltScopeBuilder` like any other, so hand-written registrations compose
with it in one graph. Nothing here is all-or-nothing.

What the build step buys you, and what this document is mostly about:

- **the graph checked at build time** — a dependency nothing registers fails the build, naming every
  gap at once, instead of failing on whichever screen resolves it first;
- **property injection** — `late final` fields filled by a generated mixin, so a class with five
  collaborators has an empty constructor;
- **twenty-three lint rules** that catch the rest in the editor.

If you want none of that, or you are migrating an existing container gradually, everything works
without the generator: [GUIDE_MANUAL.md](GUIDE_MANUAL.md).

**Words this guide uses.**

- **Scope**: a set of registrations with a lifetime of its own, such as the app, a signed-in
  session or a screen. Scopes form a tree, a child reads through its parents, and disposing a scope
  closes everything built in it.
- **Registration**: what a scope knows about a type: how to build it and how long the result lives.
- **Resolve**: ask a scope for an instance, with `get`, `getAsync` or `context.cobalt`.
- **Lifetime**: how long an instance lives. A singleton is built once and held by the scope; a
  transient is built anew on every resolve and held by whoever asked.
- **Lazy**: built on the first resolve rather than when the scope starts.
- **Override**: a replacement for a registration, put in place when a scope is built, mostly in
  tests.
- **Bootstrap**: work that has to finish before the graph is built, such as loading a config.

---

## Contents

**For a first app, read sections 1, 2, 7 and 8:** install, annotate, start the app, read in a widget.
[`examples/hello`](examples/hello) is exactly that, in one file. The rest is for when you need it —
each section answers one question.

**Then, in this order:** a scope of your own, which is the *Session scope* entry in the gallery and
[section 9](#9-scopes-that-end-before-the-app-does); then a test that swaps a dependency, which is
[`examples/testing_patterns`](examples/testing_patterns) and [section 18](#18-tests).
[`examples/codegen_basics`](examples/codegen_basics) shows what else the generator does: property
injection, a decorator, a scope per screen.

1. [Install](#1-install)
2. [Your first generated graph](#2-your-first-generated-graph)
3. [What comes out](#3-what-comes-out)
4. [Property injection](#4-property-injection)
5. [The graph has to be complete](#5-the-graph-has-to-be-complete)
6. [Composing on top of the generated root](#6-composing-on-top-of-the-generated-root)
7. [Starting a Flutter app](#7-starting-a-flutter-app)
8. [Reading from the graph in a widget](#8-reading-from-the-graph-in-a-widget)
9. [Scopes that end before the app does](#9-scopes-that-end-before-the-app-does)
10. [Closing what you registered](#10-closing-what-you-registered)
11. [Work that has to finish before the app starts](#11-work-that-has-to-finish-before-the-app-starts)
12. [Values that come from the call site](#12-values-that-come-from-the-call-site)
13. [Optional dependencies](#13-optional-dependencies)
14. [Types you did not write](#14-types-you-did-not-write)
15. [One graph, several builds](#15-one-graph-several-builds)
16. [The lint plugin](#16-the-lint-plugin)
17. [Watching the graph](#17-watching-the-graph)
18. [Tests](#18-tests)
19. [Mistakes worth knowing about in advance](#19-mistakes-worth-knowing-about-in-advance)

---

## 1. Install

The runtime ships to the app; the generator never does.

```yaml
environment:
  sdk: ^3.10.0
  flutter: ">=3.38.0"

dependencies:
  cobalt: ^1.0.0
  cobalt_flutter: ^1.0.0

dev_dependencies:
  cobalt_generator: ^1.0.0
  build_runner: ^2.15.0
  cobalt_lint: ^1.0.0
  cobalt_test: ^1.0.0
  cobalt_test_flutter: ^1.0.0
```

**The floor is the same as the other mode's**, so an application on Flutter 3.38 can start here
rather than starting in [GUIDE_MANUAL.md](GUIDE_MANUAL.md) and migrating.

One thing comes with it: on Flutter 3.38 your project resolves `analyzer 10.0.1` and
`build_runner 2.15.1`, because Flutter pins `meta 1.17.0` there and a newer analyzer wants
`^1.18.0`. On a newer Flutter it resolves 12.1.0 instead, and the generated code is the same either
way. See **Requirements** in [docs/OVERVIEW.md](docs/OVERVIEW.md#requirements) for the whole row.

A pure-Dart package — a CLI, a server, a package with no widgets — drops `cobalt_flutter` and
`cobalt_test_flutter`. Nothing in the runtime needs Flutter.

The annotations arrive with `cobalt`, which re-exports them, so one import covers both:

```dart
import 'package:cobalt/cobalt.dart';
```

Optional, and only if you want them: `cobalt_go_router`, `cobalt_bloc`, `cobalt_inspector`, and one of
`cobalt_talker` / `cobalt_logging` / `cobalt_logger`.

---

## 2. Your first generated graph

Annotate the classes. Dependencies are constructor parameters, and the generator works out what
resolves what.

```dart
import 'package:cobalt/cobalt.dart';

@cobaltInject
class Config {
  Config();

  final String environment = 'test';
}

@cobaltInject
class Repository {
  Repository(this.config);

  final Config config;
}

@cobaltInject
class Telemetry implements Disposable {
  Telemetry();

  final events = <String>[];

  void record(String event) => events.add(event);

  @override
  void dispose() => events.clear();
}
```

`@cobaltInject` is a lazy singleton — built on first resolve, held by the scope. The other lifetimes
have their own constants, and the long form takes everything else:

| Annotation | Lifetime |
|---|---|
| `@cobaltInject` | lazy singleton |
| `@cobaltSingleton` | eager singleton, built when the graph is built |
| `@cobaltTransient` | a new instance on every resolve, held by nobody |

```dart
@CobaltInject(exposeAs: ApiClient, name: 'live', dispose: closeClient)
class LiveApiClient implements ApiClient { ... }
```

`exposeAs` registers the class under an interface, which is how a consumer depends on `ApiClient`
rather than on the implementation. `name` is a qualifier, so a second registration of the same type
is legal and read with `get<Logger>(name: 'audit')`.

Name the root once, anywhere in the package:

```dart
@CobaltScopeRoot(name: 'app')
class AppScope {
  const AppScope();
}
```

Then generate:

```bash
dart run build_runner build
```

`dart run build_runner watch` while you work. Commit the output: CI regenerates and fails on a diff,
which is how stale generated code gets caught rather than shipped.

**One root per package.** `cobalt_container` aggregates the whole package into a single
`CobaltRoot`; two `@CobaltScopeRoot` classes in one package is a generation error. Two
independent generated graphs therefore need two packages — which is exactly why the examples in this
repository are separate packages rather than folders.

---

## 3. What comes out

`lib/cobalt.g.dart`, and it is worth reading once so the mode stops being a black box:

```dart
final class _RepositoryFactory implements CobaltFactory<Repository> {
  const _RepositoryFactory();

  @override
  Repository create(CobaltResolver resolver) => Repository(resolver.get<Config>());
}

final class CobaltRoot extends CobaltRootBuilder {
  const CobaltRoot();

  @override
  String get name => cobaltRootScopeName;

  @override
  void build(CobaltScope scope) {
    scope.registerLazySingleton<Config>(const _ConfigFactory());
    scope.registerLazySingleton<Telemetry>(const _TelemetryFactory());
    scope.registerLazySingleton<Repository>(const _RepositoryFactory());
  }
}

const String cobaltRootScopeName = 'app';

Future<CobaltScope> startCobalt() => CobaltApplication.start(
  root: const CobaltRoot(),
  rootName: cobaltRootScopeName,
);
```

```dart
final scope = await startCobalt();
```

Before 1.7.0 these were `$CobaltRootScope`, `$cobaltRootScopeName` and `$startCobalt`; the generator
still writes those names as deprecated aliases until 2.0. `CobaltRoot` extends
`CobaltRootBuilder`, so it carries the name from `@CobaltScopeRoot`, and with bootstrap steps a
`bootstrap()` that hands them out; [§7](#7-starting-a-flutter-app) shows both in use.

Shown without them here for readability, but the real file prefixes every imported name with an
alias derived from a hash of its URL — `_i178.CobaltFactory`. It is a hash rather than a counter so
that adding one import does not renumber all the others and turn a one-line change into a whole-file
diff.

Four things about that output are deliberate:

- **Private const factory classes, not closures.** A `const` factory holds no captured state, so a
  second start cannot reuse the first graph's objects.
- **Registrations in topological order**, worked out at build time. Property-injected fields count as
  edges too, so a bloc is always registered after what it injects.
- **No reflection and no runtime scanning.** Whatever is in that file is the whole graph.
- **`cobaltBootstrapSteps` is a getter**, not a stored list, so a restart gets fresh steps — see
  [§11](#11-work-that-has-to-finish-before-the-app-starts).

The generator formats its output with the same `dart_style` your format check uses, so the two never
disagree.

---

## 4. Property injection

A class with five collaborators does not need five constructor parameters. Declare the fields and mix
in what the generator writes beside them:

```dart
part 'counter_bloc.g.dart';

@cobaltTransient
class CounterBloc with _$CounterBloc {
  CounterBloc();

  @injected
  late final Repository _repository;

  @injected
  late final Telemetry _telemetry;

  void increment() => _telemetry.record('${_repository.hashCode}');
}
```

Three things make this safe rather than magic:

- The fields are `late final`, so they are **write-once** — assigning twice throws `LateError`.
- They may be **private**: the generated mixin is a `part` of the same library, so it can see them.
- They are **dependency edges** like any other, so ordering and the completeness check both include
  them.

The `part` directive and the `with _$ClassName` are yours to write. Forget the mixin and
`cobalt_missing_injection_mixin` says so in the editor; put `@injected` on a class the container never
registers and `cobalt_injected_field_needs_an_injectable` says that instead, because the two mistakes
have different fixes. The quick fix of the first writes the `part` directive too when it is missing.

---

## 5. The graph has to be complete

This is the thing the build step is for. A dependency nothing registers fails the build, naming every
gap at once rather than one per rebuild:

```
The graph is missing 2 registrations.
  CatalogService requires Repository<User>
  ApiGateway requires HttpClient in dev, test
Annotate the classes that provide them with @CobaltInject, or name them in
@CobaltScopeRoot(provides: [...]) when something outside the generated container
registers them.
```

Everything counts as a dependency: constructor parameters, `@injected` fields, and
`@CobaltInit(dependsOn:)`. A `@Named` qualifier is part of the key, so asking for `@Named('audit')
Logger` where only an unnamed `Logger` exists is a gap. Each environment is checked separately, so a
`dev`-only registration cannot satisfy a dependent that also runs in `prod`.

Rejected at build time as well: duplicate registrations of the same key, dependency cycles (naming
the cycle), two `@CobaltScopeRoot` classes in a package, and `@CobaltInject` on an abstract class or
one with no public generative constructor.

A **generic class** lists the instantiations it registers, one registration each:

```dart
@CobaltInject(instantiations: [Cache<Note>, Cache<User>])
class Cache<T> {
  Cache(this.store);
  final Store<T> store;
}
```

This registers `Cache<Note>` and `Cache<User>`, and each is built with its own `Store<Note>` or
`Store<User>`. `name`, `lifetime`, `dispose` and the environments apply to every one of them. A
generic class without `instantiations` is a build error, since nothing says which ones to register.
Every entry spells out each type argument (a raw `Cache` reads as `Cache<dynamic>` and is rejected).
`exposeAs` is written without type arguments: `exposeAs: Store` for `Cache<T> implements Store<T>`
registers each instantiation under its own `Store<Note>`, `Store<User>`.

`@injected` fields work the same way. The class mixes in its generated mixin with its type
parameters, and each instantiation reads the field under its own type arguments:

```dart
@CobaltInject(instantiations: [Cache<Note>, Cache<User>])
class Cache<T> with _$Cache<T> {
  Cache();

  @injected
  late final Store<T> store;
}
```

`Cache<User>` reads `Store<User>`, and a missing `Store<User>` fails the build for `Cache<User>`
alone.

Generics are fine everywhere else. `Repository<User>` and `Repository<Order>` are two separate
registrations, because `CobaltKey` is built from `Type` and those are different types.

The boundary is worth being honest about: this covers what the generator generated. A hand-written
factory resolves inside `create`, so nothing static can see what it will ask for — for those,
`cobalt_test`'s `expectGraphResolves` is the check, see [§18](#18-tests).

---

**A hand-written registration composed around the container follows the same rule.** A lazy one may
sit above `CobaltRoot().build(scope)` and still resolve what the generator registered; an
eager one may not, and the error says so — it names the missing type and adds that the scope is
still being built.

## 6. Composing on top of the generated root

The generator only sees its own package's annotations. Anything else — a value from `--dart-define`,
an object that needs the scope itself, a provider from another package — goes into a builder that
wraps the generated one:

```dart
class NotesScope implements CobaltScopeBuilder {
  const NotesScope(this.environment);

  final CobaltEnvironment environment;

  @override
  void build(CobaltScope scope) {
    CobaltRoot(environment: environment).build(scope);
    scope
      ..registerSingleton<CobaltEnvironment>(environment)
      ..registerSingleton<SessionManager>(SessionManager(scope));
  }
}
```

Wrapping rather than registering after `startCobalt()` returns is what keeps these inside phase 1 —
registered before async initializers run, not bolted on after the graph is already up.

Now tell the completeness check about them, or it will report them as missing:

```dart
@CobaltScopeRoot(name: 'app', provides: [SessionManager, CobaltEnvironment])
class AppScope {
  const AppScope();
}
```

A promise registers nothing; it only says something else will. `CobaltProvided(Logger, name: 'audit')`
promises a named one. Promise something and then fail to register it and you are back to a runtime
failure — the list is a statement you are making, not one the generator can verify.

The scope checks it instead, once the builder has run: a promised type nothing registered is reported
to observers as `onPromiseBroken`, a warning in the log and in `cobalt_inspector`, and in a debug
build also in the IDE console. It is not an error, because a test that starts `startCobalt()` or
`CobaltRoot` on its own breaks the promise on purpose.

---

## 7. Starting a Flutter app

`CobaltAppScope` owns the root: it builds the graph, publishes it to the tree, disposes it on unmount,
and turns a failed start into a screen with a retry rather than an app that dies before its first
frame.

Put it in `MaterialApp.builder`, not above `MaterialApp`. There it sits below `Theme`,
`Directionality` and `Localizations`, so `loading` and `errorBuilder` are ordinary screens instead of
a second `MaterialApp`:

```dart
void main() => runApp(
  MaterialApp(
    theme: appTheme,
    builder: CobaltAppScope.builder(
      root: const NotesScope(notesEnvironment),
      bootstrap: () => cobaltBootstrapSteps(notesEnvironment),
      rootName: cobaltRootScopeName,
      loading: const Scaffold(body: Center(child: CircularProgressIndicator())),
      errorBuilder: (context, error, retry) => StartupFailed(error: error, retry: retry),
    ),
    home: const HomeScreen(),
  ),
);
```

`bootstrap` is a function rather than a list on purpose, and the generator emits `cobaltBootstrapSteps` as
a getter for the same reason: steps hold resources, and a restart has to get new ones.

Without a wrapper of your own, the generated root carries both. The scope takes the name from
`@CobaltScopeRoot` without `rootName`, and `bootstrap()` hands out new steps on every call:

```dart
builder: CobaltAppScope.builder(
  root: const CobaltRoot(),
  bootstrap: const CobaltRoot().bootstrap,
),
```

The name is picked up on its own and the steps are not, so a widget test that pumps the app without
`bootstrap` keeps starting without them. In a debug build `CobaltAppScope` prints a reminder when a
root with steps starts without them; `bootstrap: () => const []` says it is on purpose.

`CobaltAppScope.of(context).restart()` rebuilds the graph — the same call retries a failed start.

Outside Flutter, `await startCobalt()` is the whole of it.

`startCobalt(initTimeout: ...)` bounds phase 1 — past it the start fails with `CobaltInitTimeoutError`
naming what had not been built. Manual Mode, section 8, has the details.

---

## 8. Reading from the graph in a widget

```dart
final repository = context.cobalt<Repository>();
final formatters = context.cobaltAll<NoteFormatter>();
final editor = context.cobaltWithParam<NoteEditor, NoteEditorArgs>((id: 7, draft: true));
final scope = context.cobaltScope;
```

Each resolves from the **nearest** scope above the widget and walks up from there, so a registration
in a flow or session scope shadows the root one for everything inside it.

One thing to know before it bites: `Navigator.push` builds the new route from the navigator's
context, not from the widget that pushed it. A screen that resolves fine when mounted in place will
throw `CobaltNoScopeError` when the same widget is pushed, if the provider it was reading lives
*inside* the pushing screen. Pass the scope explicitly in that case, or push below the provider.

---

## 9. Scopes that end before the app does

The generator writes the root, and a scope shorter than the app (a session, a flow, a screen) once
you declare one. A `@CobaltChildScope` marker names it and says what it is opened with, and `scope:`
puts a class into it:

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
```

From these the generator writes `SessionScope`, a `CobaltScopeBuilder` that registers `user` and
`Draft`. The build checks it the way it checks the root: `Draft` may inject what the session and the
app register, nothing in the app may inject `Draft`, and a gap fails the build naming both sides. A
scope opened under another child scope says so with `@CobaltChildScope(parent: Session)`; opened
under anything else, it reaches observers as `onScopeParentMismatch`, a warning in the log and in
`cobalt_inspector`, before the first missing registration fails. What
belongs in a session, and when it ends, stay your decisions: the annotation says neither.

A marker value is registered under its type. A bare `String`, `int`, `double`, `num` or `bool` is
then what every class in the scope asking for one receives, and it hides an unnamed one the app
registers. Name it, and inject it by the same name:

```dart
@CobaltChildScope()
class OrderFlow {
  const OrderFlow(@Named('orderId') this.orderId);
  final String orderId;
}
```

`@Named` on the field works as well. `cobalt_marker_value_needs_a_name` points at a value left bare.

The marker is named without `Scope`, which the generator appends; `SessionScope` as a marker would
give `SessionScopeScope`, and the build refuses it. A decorator goes where its target is registered:
in the root, or, for a class only child scopes register, in each of those scopes, injecting what that
scope sees. A hook is added in the root and already sees what child scopes build. A `CobaltScopeBuilder` written by hand still works next to the generated ones, from the same
public API they use.

### A session

```dart
class SessionManager {
  SessionManager(CobaltScope root) : _session = CobaltScopeHolder(root);

  final CobaltScopeHolder _session;

  CobaltScope? get scope => _session.current;

  Future<void> signIn(User user) =>
      _session.open('session:${user.id}', SessionScope(user));

  Future<void> signOut() => _session.close();
}
```

`CobaltScopeHolder` holds one session at a time: `open` closes the one before, and every `open` and
`close` runs after the ones called before it. A sign-out that arrives while a sign-in is still
starting therefore closes that session, instead of finding nothing to close and leaving it open.

`open` pushes the scope under the app, runs `SessionScope` against it and awaits `init()`; if any of
that throws, the scope is disposed before the error reaches you.

Logout is `await scope.dispose()`. No repository subscribes to a session stream, and no domain
interface grows a `reset()` method it did not want.

A scope from `open` is not in the widget tree. Below it, `context.cobalt<T>()` still reads the app
scope, and anything only the session registers fails with `CobaltNotRegisteredError`. Publish the
session to the widgets that need it:

```dart
CobaltHeldScope(
  holder: session,
  absent: const SignInScreen(),
  child: const HomeScreen(),
)
```

A new session starts `child` over: its state, and the screen scopes opened under the old session,
are closed and built again for the new user.

When the session lives exactly as long as part of the UI, let a widget own it instead. It is opened
when the widget mounts and disposed when it unmounts:

```dart
CobaltScopeWidget(builder: SessionScope(user), child: const HomeScreen())
```

When another user signs in, the widget is rebuilt with a `SessionScope` of other values. A generated
builder compares by them, so the widget closes the old session and opens one for the new user. A
builder you write is read once: give the widget `key: ValueKey(user.id)` instead.

Marker values are compared with `==`, so a value without its own `==`, such as a new `User(...)`
on every rebuild, opens the session again on each one, and a debug build says so in the console:
give the value an `==` or pass its id.

### A screen

```dart
@CobaltChildScope()
class Screen {}

CobaltScopeWidget(
  name: 'counter-screen',
  builder: const ScreenScope(),
  child: const Counter(),
)
```

Created when the widget mounts, disposed when it unmounts. The scope is published only after `init()`
completes, so even a fully synchronous graph renders one `loading` frame.

This is where `@cobaltTransient` earns its place: a transient is rebuilt on every resolve and held by
nobody, so giving it a scope of its own is what gives it a lifetime and a disposal point.

### A navigation flow

With `cobalt_go_router`, the lifetime is the flow rather than a widget you remembered to place:

```dart
class OrderFlowRoute extends CobaltShellRoute {
  OrderFlowRoute()
    : super(
        name: 'order',
        identity: _orderId,
        scope: (state) => OrderFlowScope(_orderId(state)),
        routes: [
          GoRoute(
            path: '/orders/:orderId/summary',
            builder: (_, state) => OrderSummaryScreen(orderId: _orderId(state)),
          ),
          GoRoute(
            path: '/orders/:orderId/payment',
            builder: (_, state) => OrderPaymentScreen(orderId: _orderId(state)),
          ),
        ],
      );

  static String _orderId(GoRouterState state) => state.pathParameters['orderId']!;
}
```

Navigating between `summary` and `payment` keeps one scope. Leaving the flow disposes it. `identity`
answers the one question the router cannot: whether `/orders/1` and `/orders/2` are the same flow.

Build the route table **once**, alongside the router. A new `CobaltShellRoute` instance is a different
flow as far as go_router is concerned, so rebuilding the list every frame would rebuild the scope
every frame.

Tabs work the same way with `CobaltStatefulShellRoute` and `CobaltStatefulShellBranch`, with one
behaviour worth stating plainly: a branch is kept **alive**, not kept **visible**. go_router
preserves branch navigators off-screen, so a tab's scope lives until the shell closes, not until you
switch away.

---

## 10. Closing what you registered

A scope releases what it holds, in reverse **creation** order — not declaration order, which is the
bug hand-written containers have. Dart has no structural typing, so a matching `dispose()` method is
not enough on its own:

```dart
@cobaltInject
class Cache implements Disposable {
  @override
  void dispose() { ... }
}

@cobaltInit
class Database implements AsyncInitializable, AsyncDisposable {
  @override
  Future<void> init() async { ... }

  @override
  Future<void> dispose() async { ... }
}
```

For a type you cannot change — from the SDK, from another package, behind a base class — name the
teardown in the annotation. It takes a top-level function, because an annotation argument has to be
a constant:

```dart
Future<void> closeClient(http.Client client) => client.close();

@CobaltInject(dispose: closeClient)
class ApiClientHolder { ... }
```

`dispose:` only means anything on a registration the scope holds. On `@cobaltTransient` or on a class
with `@CobaltParam` it is a build error rather than a callback that never runs, because a transient is
not the scope's to close.

### Flutter types that look closable and are not

`ChangeNotifier.dispose` matches `Disposable.dispose` exactly, and is still invisible to the scope.
Say so:

```dart
@cobaltInject
class Filters extends ChangeNotifier implements Disposable {}
```

For blocs, `cobalt_bloc` is the one line:

```dart
@cobaltInject
class CounterCubit extends Cubit<int> with CobaltBloc {
  CounterCubit() : super(0);
}
```

or, where a mixin will not reach, `@CobaltInject(dispose: closeBloc)`.

Then hand it to the widget tree with `BlocProvider.value`, never `BlocProvider(create:)` — the latter
closes what it was given when it unmounts, while the scope still holds it and will hand out the dead
object on the next resolve.

`cobalt_registration_is_never_released` catches all of this in the editor: a registered class with a
`dispose()` or `close()` the scope cannot see.

### When teardown goes wrong

It is best-effort by design. A step that throws is recorded and the rest still run; the whole tree
has one deadline; and the scope always reaches `disposed`. What did not finish is listed in
`CobaltDisposeError` — `failures`, `timeouts`, `hasTimeout` — instead of the first failure hiding the
other nine.

A second `dispose()`, and a parent closing a child that is already closing, waits for the teardown
in progress and completes without an error: only the call that started it throws
`CobaltDisposeError`, and only its `timeout` counts, while a parent still stops waiting at its own
deadline. A call made from inside that teardown, from an `AsyncDisposable.dispose` or an observer,
returns at once instead of waiting for itself.

`adopt` ties an object to a scope's life without it being a dependency:

```dart
scope.adopt(subscription, dispose: (it) => it.cancel());
```

---

## 11. Work that has to finish before the app starts

Two phases, answering different questions.

**Phase 0 — `@CobaltBootstrap`.** Before the container exists: platform bindings, remote config,
anything the graph itself needs. Steps run strictly in order — `order` first, then name, so the
output is stable — and can inject nothing, because there is nothing to inject from yet. A bootstrap
step whose constructor takes required parameters is a build error, and
`cobalt_bootstrap_step_cannot_inject` says so before that.

```dart
@CobaltBootstrap(order: 0)
class BindPlatform implements CobaltBootstrapStep {
  const BindPlatform();

  @override
  String get name => 'bind-platform';

  @override
  Future<void> run() async => WidgetsFlutterBinding.ensureInitialized();
}
```

Once they have run, the root scope adopts them, so a step that opened something has it closed at
teardown — last, after everything built on top of it. If a step fails, the ones that already ran are
released in reverse before the error is rethrown.

**Phase 1 — `@CobaltInit`.** Inside the container: async singletons, built in dependency order.

```dart
@cobaltInit
class SearchIndex implements AsyncInitializable {
  SearchIndex(this._database);

  final Database _database;
  final _terms = <String>[];

  @override
  Future<void> init() async => _terms.addAll(await _database.terms());
}
```

`AsyncInitializable` is the interface the annotation implies. Only the `init()` *method* is required
— the parser and the lint rule both look for it by name — but declaring the interface is what makes
the contract visible to a reader, and it is what every error message about a missing `init()` tells
you to do.

The generated factory constructs the object, awaits `init()`, and registers it as an async singleton
with `dependsOn` translated into `CobaltKey`s. Independent initializers on the same level run together
through `Future.wait`; only what actually depends waits.

A constructor parameter is an ordering edge of its own. When it takes an async registration of the
same scope, the generator adds that key to `dependsOn`, so `SearchIndex` above waits for `Database`
without saying so. A dependency the parent scope registers needs nothing: the parent finished its
`init()` before the child opened. An override of the dependency does not break the start either,
as long as it builds nothing asynchronously or is an `.asyncSingleton`: the scope does not wait for
a key `.value` replaced, and waits for an `.asyncSingleton` as for the registration. A `.lazyAsync`
or `.asyncTransient` in place of such a dependency fails the start, because the generated consumer
reads it with a synchronous `get`.

`dependsOn` by hand is an ordering edge, not an injection, and what you write is merged with what
is derived. Write it for an order with no injection behind it, and for the three cases the
generator leaves alone:

- a **nullable** parameter: `Database?` gets `null` in a build without `Database`, and an edge
  there would fail the start;
- a **named** dependency, `@Named('main') Database`: `dependsOn` lists types, not names;
- a dependency that is async in **only some** of the environments the class is in.

`@injected` fields are not read for ordering either. Naming a key that is registered but **not**
async is a build error rather than the silent no-op it looks like: there is no build to wait for.

`CobaltApplication.start` returns when both phases are done, so there is no `allReady()` to call and no
"registered but not ready" state to reason about.

### Built when first asked for

Phase 1 builds everything at startup. For something expensive that lives as long as the app but is
wanted by few screens, mark it lazy, and nothing is built until the first `getAsync`:

```dart
@CobaltInit(lazy: true)   // or @cobaltLazyInit
class SearchEngine implements AsyncInitializable {
  SearchEngine(this._index, this._clock);

  final Model _index;     // itself lazy — the generated factory awaits it
  final Clock _clock;     // an ordinary registration, read as usual

  @override
  Future<void> init() async => _index.warmUp();
}
```

On a module member returning a `Future`, the same is `@CobaltInject(lazyInit: true)`.

The generator registers it with `registerLazyAsyncSingleton`, and its factory awaits
`getAsync` for every dependency that is lazy too. Three things are build errors, because each would
fail on the device instead:

- a synchronous or eager async class that injects a lazy one — there is nothing to hand it until
  someone awaits; make the dependent lazy as well, or resolve it with `getAsync` where it is needed;
- an `@injected` field of a lazy type on any class — fields are filled synchronously;
- `dependsOn` pointing at a lazy registration, or declared on one — `dependsOn` orders `init()`,
  and a lazy registration is not built by `init()`.

At run time it behaves as described in the manual guide: concurrent calls share one build, a failed
build is retried by the next call, `get` before the first `getAsync` throws `CobaltLazyAsyncError`,
and teardown waits for a build in flight. In a widget, `CobaltAsyncBuilder<SearchEngine>` shows
`loading` while the first screen builds it and renders straight away on every screen after.


To have it ready before a screen opens, warm it up: `CobaltAppScope(warmUp: [CobaltKey(SearchEngine)])`
starts the build as soon as the graph is up, behind the app rather than behind `loading`, and
`scope.warmUp([...])` does the same from anywhere else. A screen that asks meanwhile waits for that
build instead of starting a second, and failures arrive together as a `CobaltWarmUpError`.


### Built anew on every call

A transient `@CobaltInit` class is built by every `getAsync`: each call constructs it, awaits
`init()`, and hands it over. The scope keeps none of them.

```dart
@cobaltTransient
@cobaltInit
class Report implements AsyncInitializable {
  Report(this._service);

  final ReportService _service;

  @override
  Future<void> init() => _service.assemble(this);
}

final report = await scope.getAsync<Report>();
```

On a module member returning a `Future`, the same is `@cobaltTransient`. The generator registers it
with `registerAsyncTransient`, and its factory awaits `getAsync` for every lazy dependency. The same
three things are build errors as for a lazy registration — a synchronous or eager async class
injecting it, an `@injected` field of its type, and a `dependsOn` naming it — and two more on the
class itself: `lazy: true`, because a lazy registration is one shared instance, and `dependsOn`,
because it is not built by `init()`. A `dispose:` is refused as on any transient.

---

## 12. Values that come from the call site

Half of an object comes from the graph and half from whoever is building it. Mark the half the
container cannot know:

```dart
@cobaltInject
class Greeting {
  Greeting(this._config, {@cobaltParam required this.name, @cobaltParam required this.loud});

  final Config _config;
  final String name;
  final bool loud;
}
```

**A marked parameter always comes from the call site, even when the container could build one.**
`@cobaltParam Draft draft` puts `Draft` in the record whether or not `Draft` is registered, and the
completeness check stops asking for it. That is what marking means, and there is no diagnostic for
marking something the graph already has — so if a value stops arriving, look here before looking at
the registration.

The generator writes the argument type beside the container as a named record and registers a
parameterized factory:

```dart
// typedef GreetingArgs = ({String name, bool loud});
final greeting = context.cobaltWithParam<Greeting, GreetingArgs>((name: 'Cobalt', loud: false));
```

The `$GreetingArgs` spelling of earlier releases still compiles and is deprecated; it goes in 2.0.
When two classes would share a plain name, the generator writes only `$` names, as before.

A named record rather than positional even for a single argument: adding a second changes the
contents of the type, not its name or the shape of the call.

Two rules the generator enforces:

- Marked parameters are **exempt** from the completeness check and from ordering. Nothing registers a
  `String`, and nothing should try.
- They must be **required or nullable**. A record has no defaults, so `@cobaltParam this.draft = false`
  would leave the caller obliged to pass `draft` while the default it was given is dead. That is a
  build error rather than a surprise.

Resolving one with plain `get<T>()` throws `CobaltParamRequiredError`; passing the wrong type throws
`CobaltParamTypeError` naming the key and both types.


### Built asynchronously

On an `@CobaltInit` class the build is async. Each call constructs it, awaits `init()`, and hands it
over:

```dart
@cobaltInit
class Document implements AsyncInitializable {
  Document(this._store, {@cobaltParam required this.id});

  final DocumentStore _store;
  final int id;

  @override
  Future<void> init() => _store.load(this);
}

// typedef DocumentArgs = ({int id});
final document = await scope.getAsyncWithParam<Document, DocumentArgs>((id: 42));
```

The generator emits a `CobaltAsyncParamFactory` and registers it with `registerAsyncParamFactory`.
It is built per call, never in phase 1, so the build refuses `lazy: true` and `dependsOn` on such a
class and a `dependsOn` naming it; its factory awaits any lazy dependency through `getAsync`.

---

## 13. Optional dependencies

A `?` on the type is the whole spelling — there is no annotation, because without the `?` the field
could not hold null anyway:

```dart
@cobaltInject
class Reporter {
  Reporter(this.clock, this.telemetry);

  final Clock clock;
  final Telemetry? telemetry;
}

@cobaltInject
class Dashboard with _$Dashboard {
  Dashboard();

  @injected
  late final Telemetry? _telemetry;
}
```

Both resolve through `getOrNull`, so a graph that registers no `Telemetry` injects null instead of
failing the build.

Nullability is not part of the registration **key** — `Foo?` still reads the `Foo` registration — and
an optional dependency is still an ordering edge when something does register it. `getOrNull` returns
null only for "nothing is registered": an async singleton asked for before `init()` still throws,
because "not ready" and "not there" are different facts.

A **default value** is the other way to make a constructor parameter optional. When nothing in the
graph registers its type, the generator leaves it out of the call and the default applies; when
something does, it is injected like any other dependency:

```dart
@cobaltInject
class Api {
  Api(this.client, {this.retries = 3});

  final HttpClient client;
  final int retries;
}
```

`retries` gets 3, since nothing registers an `int`. A positional parameter can be left out only from
the end: one with a default before an injected one is still a build error, which says to make it
named.

---

## 14. Types you did not write

`@CobaltInject` goes on a class, so it only reaches classes you own. A module is the way in for
everything else — a client from another package, a value the SDK hands you:

```dart
Future<void> closeClient(http.Client client) => client.close();

@cobaltModule
class NetworkModule {
  const NetworkModule();

  @cobaltInject
  Dio dio(AppConfig config) => Dio(BaseOptions(baseUrl: config.apiBase));

  @CobaltInject(dispose: closeClient)
  http.Client client() => http.Client();

  @cobaltSingleton
  Future<SharedPreferences> get prefs => SharedPreferences.getInstance();
}
```

The annotation on the class carries nothing: every member configures its own registration with the
same annotations a class uses — lifetime, `name`, `exposeAs`, `dispose`, environments — and its
parameters are resolved like constructor parameters.

The rules, each with a reason:

- The class needs a public **`const` constructor taking no arguments**, so the emitted factory holds
  `const NetworkModule()` and carries no state.
- Returning **`Future<T>` is the only async signal.** Such a member becomes an async singleton, and
  the order between async members is worked out by the generator rather than written by hand.
- Members **cannot be abstract.** Building a class from its own constructor is what `@CobaltInject`
  already means; there is no second way to say it.
- `@CobaltParam` is **not** allowed on a member. A module registers types you did not write; a value
  from the call site belongs to a class you did.

Members participate in everything a class does: duplicate detection, topological ordering, and the
completeness check.

### Wrapping a registration

`@CobaltDecorates` wraps what a registration hands out without touching its class — logging,
retries, a cache, a metric around a client from another package:

```dart
@CobaltDecorates(ApiClient)
class LoggingApi implements ApiClient {
  LoggingApi(this._inner, this._log);

  final ApiClient _inner;
  final Logger _log;
}
```

The class is not registered. The generator emits a `CobaltDecorator` around it and a
`scope.decorate<ApiClient>(...)` in `build()`, so every `get<ApiClient>()` — injected fields
included — receives the wrapper. `examples/codegen_basics` has one on `Repository`.

The rules, each with a reason:

- The class **implements the target** and takes **exactly one** constructor parameter of that type:
  the instance it wraps. Every other parameter is resolved from the scope that owns the
  registration, `@Named` included. `@CobaltParam` is refused — the scope applies a decorator,
  and there is no call site.
- **`@injected` fields** work as on any class: mix in the generated `_$ClassName`, and the
  generated decorator fills them right after construction, from the same resolver. They count as
  the decorator's dependencies in every check below.
- Two decorators of one registration need an **`order:`**; the lower one is innermost. The build
  refuses to guess, and refuses two equal orders. Decorators whose environments never meet do not
  compete.
- The target has to be **registered wherever the decorator is active**, or named in `provides:`.
  Its dependencies go through the completeness check like any class's, and a decorator needing
  something that depends on its own target is a cycle.
- A decorator **cannot take a lazy async registration**: it runs synchronously, when the instance
  is handed out. Wrapping a lazy one is fine.
- An async class that resolves a decorated registration while phase 1 runs **waits for what the
  decorator resolves**. The generator adds that to its `dependsOn` — on the consumer, not the
  target, so an override of the target keeps the wait.

At runtime it is the same `decorate` as in Manual Mode: a retained registration is decorated once
and shared, an override is decorated like the registration it replaced, and the scope closes the
inner instance, never the decorator.

`@CobaltDecorates(ApiClient, allNames: true)` wraps **every registration of the type**, named or
not, and becomes `scope.decorateAll<ApiClient>(...)`. It cannot be combined with `name:`, needs at
least one registration of the type wherever it is active, and competes for `order:` with the
decorators of each registration it wraps.

A decorator of a root registration stays in the root. A child scope that registers the same key
shadows it, and what the child hands out is not wrapped: `@CobaltDecorates` has no `scope:` to
reach it. Drop the registration from the child scope, or give it another name (for
`allNames: true` only dropping it helps); `cobalt_decorator_misses_a_shadowing_scope` points at the
decorator that misses one. It stays silent where it cannot be sure: registrations restricted by
`@CobaltEnvironment`, a name it cannot read, or two types of the same name.


**Hooks.** `@cobaltHookAll` on a class that extends `CobaltHook<T>` adds it to the generated root
scope — `scope.hookAll<T>(...)`, emitted before every registration so an eager one already passes
through it. It runs on every `T` the graph builds, whichever registration built it, and cannot
replace it (see Manual Mode, section 3, for why a decorator cannot do that). The class needs a
constructor without required parameters — hooks are added before anything is built, so there is
nothing to inject yet; it resolves what it needs from the `resolver` its `onBuilt` receives. Several
are added by `order:`, then by class name; `@CobaltEnvironment` restricts one like any registration.

```dart
@cobaltHookAll
final class JoinRegistry extends CobaltHook<Loggable> {
  const JoinRegistry();

  @override
  void onBuilt(Loggable instance, CobaltResolver resolver) =>
      resolver.get<LogRegistry>().add(instance);
}
```

---

## 15. One graph, several builds

Skip this until one build genuinely needs a different implementation than another. A project that
never writes `@CobaltEnvironment` has one graph, every registration belongs to it, and `startCobalt()`
takes no argument at all.

```dart
@CobaltInject(exposeAs: ApiClient)
@CobaltEnvironment.prod
@CobaltEnvironment.stage
class LiveApiClient implements ApiClient { ... }

@CobaltInject(exposeAs: ApiClient)
@CobaltEnvironment.dev
@CobaltEnvironment.test
class FakeApiClient implements ApiClient { ... }
```

```dart
final scope = await startCobalt(environment: CobaltEnvironment.prod);
```

The annotation repeats rather than taking a list: a registration belongs to a *set* of environments
while startup picks exactly *one*. `dev`, `stage`, `prod` and `test` are constants, not a closed set
— `@CobaltEnvironment('canary')` behaves identically.

The generated container takes the choice as a field and guards only the restricted registrations,
which is exactly what you would write by hand:

```dart
if (environment.matches(const <String>{'dev', 'test'})) {
  scope.registerLazySingleton<ApiClient>(const _FakeApiClientFactory());
}
```

Three things follow:

- **It stays opt-in to the end.** The parameter appears only once something names an environment, and
  even then defaults to `CobaltEnvironment.defaultEnvironment` — the single environment an unsplit
  graph lives in. That default matches unrestricted registrations and nothing else, so starting a
  split graph without choosing leaves the split types unregistered and the first resolve fails saying
  so, rather than quietly handing back the wrong class.
- **Nothing is registered twice.** Two registrations of the same key whose environments overlap are a
  build failure naming both — including the case where one names no environment at all, since an
  unrestricted registration is present everywhere.
- **Completeness is checked per environment**, so a `dev`-only registration cannot satisfy a
  dependent that also runs in `prod`.

Bootstrap steps take environments too. When any of them does, `cobaltBootstrapSteps` becomes a function of
the chosen environment, and skipped steps never run and never get adopted.

A child scope inherits the environment. The generated root records the one it is built with on its
scope, `scope.environment`, and a generated child scope builder that is not given one takes it from
there: `SessionScope(user)` under a root started for `prod` registers the session's `prod` classes.
`SessionScope(user, environment: CobaltEnvironment.dev)` overrides it for that scope and the scopes
below. A hand-written builder reads `scope.environment` the same way.

`cobalt_environment_needs_a_registration` catches the case where `@CobaltEnvironment` sits on a class
nothing registers, where it silently does nothing.

---

## 16. The lint plugin

Twenty-three rules, built on the same parsing layer the generator uses, so a mistake surfaces in the editor
rather than only when `build_runner` runs.

```yaml
# analysis_options.yaml
plugins:
  cobalt_lint: ^1.0.0
```

| Rule | Catches |
|---|---|
| `cobalt_missing_injection_mixin` | `@injected` fields without `with _$ClassName`, on a class the container registers or applies as a decorator |
| `cobalt_injected_field_needs_an_injectable` | `@injected` fields on a class the container neither registers nor applies as a decorator |
| `cobalt_param_needs_an_injectable` | `@CobaltParam` on a class the container never registers |
| `cobalt_injected_field_must_be_late_final` | `@injected` on a mutable, non-late, or static field |
| `cobalt_injectable_must_be_constructible` | `@CobaltInject` on an abstract class or one with no public generative constructor |
| `cobalt_init_requires_init_method` | `@CobaltInit` on a class with no `init()` |
| `cobalt_bootstrap_requires_run_method` | `@CobaltBootstrap` on a class with no `run()` |
| `cobalt_bootstrap_step_cannot_inject` | a bootstrap step whose constructor takes required parameters |
| `cobalt_environment_needs_a_registration` | `@CobaltEnvironment` on a class nothing registers |
| `cobalt_dependency_is_not_registered` | an injected dependency nothing in the package registers, or a decorator's target or dependency nothing registers, or one only a child scope the class cannot see registers |
| `cobalt_dependency_cycle` | an injectable class that depends, eventually, on itself — including through a decorator of it |
| `cobalt_registration_is_never_released` | a registered class with a `dispose()` or `close()` the scope cannot see |
| `cobalt_resource_is_never_closed` | A registration holds something closeable and offers no way to close it |
| `cobalt_lazy_registration_injected_synchronously` | a lazy async registration injected where nothing can wait for it — a synchronous or eager constructor, an `@injected` field, or a decorator |
| `cobalt_async_transient_read_synchronously` | `get`, `getOrNull`, `getAll` or `context.cobalt` on an async transient, which always throws — resolve it with `getAsync` |
| `cobalt_read_does_not_match_registration` | a read that always throws: `get`, `getAsync` or `context.cobalt` on a registration that takes a call-site value, `getWithParam` on one built asynchronously from it, or `getWithParam` on one that takes none |
| `cobalt_depends_on_lazy_registration` | `@CobaltInit(dependsOn: [...])` naming a lazy async registration, which `init()` never builds |
| `cobalt_override_needs_type_argument` | a `CobaltOverride` or `CobaltParamOverride` with no type argument, so Dart infers the key it replaces |
| `cobalt_decorator_misses_a_shadowing_scope` | a decorator of a root registration whose key a child scope registers too, so the child hands it out unwrapped |
| `cobalt_marker_value_needs_a_name` | a `String`, `int`, `double`, `num` or `bool` value of a `@CobaltChildScope` marker without `@Named` |
| `cobalt_hook_added_too_late` | `hookAll` after an eager registration or a `get` on the same scope — in one cascade or earlier in the block — which the scope refuses with `CobaltHookError`; add hooks before anything is built |
| `cobalt_registration_is_not_generated` | a registered class that `lib/cobalt.g.dart` does not mention yet, annotated after the last build: run `build_runner` |
| `cobalt_bloc_provider_closes_a_scoped_bloc` | `BlocProvider(create:)` handing out a bloc read from a scope, which closes it while the scope still holds it: use `BlocProvider.value` |

Seven of the rules also offer a quick fix in the IDE: it writes the missing `late final`, mixin,
`@cobaltInject`, `lazy: true` or `implements Disposable` for you. The
[package README](packages/cobalt_lint/README.md#quick-fixes) lists which rule fixes what.

Two things about wiring it up cost real time:

1. The `plugins:` section **only works at the root of a package or workspace**. In a nested
   `analysis_options.yaml` it is silently ignored — no error, no diagnostics. For the same reason
   `dart analyze <nested/dir>` does not apply it; analyze the workspace root.
2. The analysis server caches its build of the plugin per context. "The rule does not fire" usually
   means a stale build, not a wrong rule — touch the plugin's file, or restart the server.

The last two rules answer questions the generator answers too, only earlier and without a full build.
They are deliberately quieter than the generator: they read a syntactic index of the package, so
where the index cannot be sure, they say nothing rather than reporting something that is fine. The
build is the authority; the editor is the fast path.

---

## 17. Watching the graph

Observers see scopes appearing, instances being built, startup finishing, teardown failing. Pass them
where the graph is created; every scope pushed below inherits them.

`startCobalt()` does not take observers — it is the short path. Once you want them, go through the
builder you are already composing:

```dart
final scope = await CobaltApplication.start(
  root: const NotesScope(notesEnvironment),
  bootstrap: cobaltBootstrapSteps(notesEnvironment),
  rootName: cobaltRootScopeName,
  observers: [CobaltLogObserver(const CobaltDeveloperLogSink())],
);
```

In a Flutter app it is the `observers:` parameter of `CobaltAppScope.builder`.

Callbacks get `CobaltScopeRef` and `CobaltKey` — descriptions, not live objects — and an exception
thrown from one is swallowed: watching must not be able to break what it watches. Resolution is not
reported; a cache hit is the hot path, and what is worth seeing is an instance being *built*.
Each build is timed: `onInstanceBuilt` follows `onInstanceCreated` with how long it took — the whole
wall time, the builds it resolved and every `await` included — and the log observers write it into the
same line.

Just before it, `onInstanceSelfTime` says how much of that the build spent on itself, without the
builds it waited on, and the log record carries it as `selfTook`. That is the number that finds what is
slow: the whole time of a class that resolves a slow dependency is mostly the dependency's.

| Package | Shape |
|---|---|
| `cobalt_talker` | an observer, one coloured log type per event family |
| `cobalt_logging` | a sink over dart.dev `logging` |
| `cobalt_logger` | a sink over `logger` |

Anything else is one callback, so no logger is locked out for want of a package:

```dart
CobaltLogObserver(CobaltLogSink.from((r) => myLogger.debug(r.message)))
CobaltLogObserver(CobaltLogSink.from((r) => gelf.send(r.toStructured())))
```

The record is not just a string: `level`, `scope`, `key`, `error`, `stackTrace` and `kind` are all
there, and `kind` is a value — `CobaltEventKind.scopeInitFailed` rather than a sentence you would have
to parse.

### What the start spent its time on

`CobaltStartupObserver` collects the bootstrap steps and what the start builds in the root scope,
eager and async singletons, and sums them up once the start has returned:

```dart
final startup = CobaltStartupObserver();
final app = await CobaltApplication.start(
  root: const CobaltRoot(),
  observers: [startup],
);
print(startup.report);
```

```
Startup took 412ms.
Bootstrap: 120ms in 2 steps, the slowest LoadRemoteConfig (90ms).
Slowest builds:
  SearchIndex 250ms, 210ms waiting for its dependencies
  Database 210ms
```

A build that mostly waits is not the one to speed up: look at what it waits for. A lazy singleton a
screen builds later is not part of the start. In Flutter, pass it to `observers:` of `CobaltAppScope`
and read `report` once the first screen shows.

### Crash reports are a different shape

What makes a report actionable is not the exception; it is what the graph was doing beforehand.

```dart
observers: [
  CobaltErrorObserver(
    CobaltErrorSink.from((report) => Sentry.captureException(
      report.error,
      stackTrace: report.stackTrace,
      withScope: (scope) => scope.setContexts('cobalt', report.toStructured()),
    )),
  ),
],
```

The trail is a ring of 20 records kept at every level, including the per-instance ones a log sink
drops. The threshold is `error`, not `warning` — a teardown failure does mean a leak, but paging a
paid service on every hiccup is how reports stop being read. Lower it with `reportAt`.

### On screen, while the app runs

```dart
final log = CobaltInspectorLog();

// observers: [log]

CobaltInspectorScreen(log: log, scope: context.cobaltScope)
```

Three tabs: the live scope tree with each registration's lifetime and who owns it, what has actually
been built — with how long each build took, the slow ones marked — and everything reported, searchable and pausable. Opening the tree builds nothing —
materialising a lazy singleton to display it would change what you came to look at.

---

## 18. Tests

The first thing to know is a trap, not an API. `testWidgets` runs its body inside a fake-async zone,
where a `Future.delayed` in an initializer never completes. **Build the graph in `setUp`**, and keep
whole-graph assertions in a plain `test`.

```dart
late CobaltScope scope;

setUp(() async {
  scope = await cobaltTestScope(root: const CobaltRoot());
});
```

The generated builder goes straight in, exactly as the app uses it. `cobaltTestScope` and
`cobaltTestRoot` dispose with the test, which is the part that is easy to leave out — and leaving it
out leaks into the next test rather than failing.

### Overriding

Hand the replacement to the generated start function, or to the test helper that calls it. It lands
in the root, where everything generated is registered, and the generated registration of the same
key is skipped rather than rejected as a duplicate:

```dart
final scope = await cobaltTestScope(
  root: const CobaltRoot(),
  overrides: [CobaltOverride<ApiClient>.value(FakeApiClient())],
);
```

`startCobalt(overrides: [...])` takes the same list, and `CobaltAppScope(overrides: () => [...])`
a function called on every start, so a restart does not get back a value the previous graph already
closed — a flavour or a debug menu is the case in an app. `.value` takes a built object, `.lazy` and
`.transient` a factory, `.asyncSingleton`, `.lazyAsync` and `.asyncTransient` an async factory, and
`CobaltParamOverride<T, P>` a parameterized one. An eager singleton is
emitted as `registerEagerSingleton`, so an overridden one is never built at all.

An override is never silent: observers receive `onRegistrationOverridden`, and `overriddenKeys`
lists what is replaced. Name the type argument — inside the list Dart infers it as `Object`, which
the scope refuses as soon as it is created.

`.asyncSingleton` is built during `init()` and takes `dependsOn` and `dispose`, so a double of an
`@CobaltInit` class still waits for what it needs. `.lazyAsync` is built only by the first
`getAsync`, and `.asyncTransient` by every one: in place of a dependency a consumer reads with a
synchronous `get`, they fail the start — use `.value` or `.asyncSingleton` there.

`CobaltScopeWidget`, the scoped widgets and every flow-owning route take `overrides` too, as a
function called each time their scope is created — the way to mount one screen in a widget test with
a double in place. They replace what that scope registers; a key an ancestor owns is overridden on
the ancestor, and asking the child to do it fails naming the owner.

Shadowing from a child scope still works, and reaches only what is resolved from the child:

```dart
final overrides = scope.pushForTest()
  ..registerSingleton<ApiClient>(FakeApiClient());
```

**A factory runs on the scope that owns its own registration**, and everything generated lives in
the root, so every generated consumer keeps the real `ApiClient`. `ownerOf<T>()` says so before the
test does:

```dart
expect(scope.ownerOf<Repository>(), same(scope.root));
```

A generated child scope is opened in a test the way the app opens it, with `openForTest` from
`cobalt_test`, and disposed when the test ends:

```dart
final session = await app.openForTest(
  SessionScope(user),
  overrides: [CobaltOverride<SessionActivityLog>.value(FakeActivityLog())],
);
```

The overrides replace what `SessionScope` registers, so every consumer inside the session sees them.

### What still needs checking at run time

The completeness check covers the generated container. Two things sit outside it and are worth a
test:

```dart
await expectGraphResolves(scope);
```

The first is anything you promised with `provides:` — the check trusted you. The second is any
hand-written registration you composed in ([§6](#6-composing-on-top-of-the-generated-root)).

It is terminal: resolving *is* the check, so afterwards every lazy singleton is built and the
teardown order is different. Put it in a test of its own. A parameterized registration is reported by
name as `unchecked` rather than skipped in silence — hand it a sample to cover it:

```dart
await expectGraphResolves(scope, params: {CobaltKey(Greeting): (name: 'x', loud: false)});
```

### Keeping the graph's shape

The generator keeps the graph complete; a snapshot is what shows a change in its shape — a
`@cobaltTransient` that became a lazy singleton reads as one changed line. `describeGraph` renders
each scope's registrations — kind, overrides, decorators — without building anything, and
`expectGraphSnapshot` compares that with a file kept next to the tests:

```dart
test('the graph keeps its shape', () async {
  final app = await cobaltTestScope(root: const AppScope(), rootName: 'app');
  expectGraphSnapshot(app, 'test/app_graph.snapshot');
});
```

```text
scope "app"
  Clock — lazySingleton
  Greeter — lazySingleton
  GreetingStore — lazySingleton, decorated: Logging
```

A registration added, a lifetime changed or a decorator added fails the test with a diff, so the
change is read in review instead of discovered on a device. Accept it by rewriting the file —
`COBALT_UPDATE_SNAPSHOTS=1 flutter test`, or `update: true` — and commit it. A snapshot that does not
exist yet fails too, rather than being written and passing: in CI that would check nothing. Reading
and writing the file need a file system; on the web, compare `describeGraph(scope)` with a string.

A key can hide what it builds — `ApiClient` is `FakeApiClient` in one build and `LiveApiClient` in
another. The snapshot shows it when the factory says, as `ApiClient — lazySingleton, as
LiveApiClient`, and lists what the scope adopted — the bootstrap steps a start ran — as
`adopted: BindPlatform, ReportCrashes`. With one snapshot per environment, a review sees how the
builds differ:

```dart
test('each environment keeps its shape', () async {
  await expectGraphSnapshots(
    (environment) => cobaltTestScope(
      root: CobaltRoot(environment: environment),
      bootstrap: cobaltBootstrapSteps(environment),
      rootName: cobaltRootScopeName,
    ),
    environments: {CobaltEnvironment.dev, CobaltEnvironment.prod},
    directory: 'test/snapshots',
  );
});
```

One file each — `test/snapshots/dev.txt`, `prod.txt` — every environment checked before anything
fails, and the failure names each one that moved. `examples/notes_app` keeps four.

`describeGraphMermaid(scope)` draws the same facts as a Mermaid flowchart — scopes as nested
subgraphs, registrations as boxes — for a fenced `mermaid` block that GitHub renders in a README or a
pull request.

### Fixtures

```dart
final scope = cobaltTestRoot()
  ..registerLazySingleton<Clock>(FnFactory((_) => FixedClock(DateTime(2026))))
  ..registerSingleton<Config>(const Config())
  ..registerAsyncSingleton<Db>(AsyncFnFactory((_) async => Db()));

await scope.init();
```

These save writing a factory class per stub in tests that do not want the whole generated graph.
Async registrations have to exist **before** `init()`, which is why fixtures go into a fresh root
rather than into a scope that has already started.

`DisposeRecorder` is the fixture for teardown assertions, with a log per instance rather than a
shared one, so a scope disposed after the test that made it cannot report into the next.
`CapturingObserver` collects events for assertions about what the graph did.

### Widget tests

`cobalt_test_flutter` carries the two helpers whose obvious spelling is wrong:

```dart
await settle(tester);                    // not pumpAndSettle: it spins forever on a loading indicator
final scope = mountedRootScope(tester);  // the app's graph, from below the MaterialApp builder
```

### Keeping generated code honest in CI

Regenerate and fail on a diff:

```bash
dart run build_runner build
git diff --exit-code
```

Without it, generated output drifts from the annotations and nobody notices until the graph is wrong
at run time.

---

## 19. Mistakes worth knowing about in advance

Each of these was found the hard way, in this repository or in the applications it was written for.

- **Not committing `cobalt.g.dart`, or committing a stale one.** Regenerate in CI and diff. This is
  the mode's one real maintenance obligation.
- **Two `@CobaltScopeRoot` classes in one package.** A build error, and the fix is two packages —
  `cobalt_container` aggregates a whole package into one root.
- **`@CobaltInject` on a generic class without `instantiations`.** Rejected: nothing tells the
  generator which instantiations to register. List them, as in
  `@CobaltInject(instantiations: [Cache<Note>, Cache<User>])`, with every type argument spelled out,
  or annotate a concrete subtype. Beside `instantiations`, `exposeAs` is written without type
  arguments. Generics work fine as dependencies and as `exposeAs` targets.
- **`@injected` without `with _$ClassName`.** The fields stay unassigned and the first read throws
  `LateError`. The lint says so first.
- **Promising with `provides:` and then not registering it.** The check believed you, so the failure
  moves to run time. Cover it with `expectGraphResolves`.
- **Building the graph inside `testWidgets`.** Fake-async, no completion, a timeout with nothing to
  point at. `setUp`.
- **Overriding below the consumer.** The factory runs on the owning scope. `ownerOf<T>()` tells you
  before the assertion does.
- **`BlocProvider(create:)` for a bloc the scope owns.** Two owners, and the widget wins first.
  `BlocProvider.value`.
- **A `ChangeNotifier` or `Cubit` registered without saying it is closable.** Built, used, never
  closed, silently. `implements Disposable`, `with CobaltBloc`, or `dispose:`.
- **An old `dart` first on PATH.** It fails quietly and in the wrong place — `dart analyze` reports
  phantom issues against the wrong analyzer, and generated output shifts between formatter versions.
  Check `dart --version` before believing a run.

---

## Where to go next

- [GUIDE_MANUAL.md](GUIDE_MANUAL.md) — the same runtime without the build step, and what composes
  with what.
- [docs/OVERVIEW.md](docs/OVERVIEW.md) — what Cobalt is, and why each decision went the way it did.
- [MIGRATION.md](MIGRATION.md) — from `get_it` and `injectable`, including what does not translate.
- `examples/codegen_basics` is the smallest generated setup, and `examples/notes_app` the largest.
  Both run from the gallery: `cd examples/gallery && flutter run`.
