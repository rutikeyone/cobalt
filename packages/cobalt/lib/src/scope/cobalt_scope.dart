import 'dart:async';
import 'dart:developer' as developer;

import 'package:cobalt/src/bootstrap/cobalt_child_scope_builder.dart';
import 'package:cobalt/src/bootstrap/cobalt_scope_builder.dart';
import 'package:cobalt/src/decorator/cobalt_decorator.dart';
import 'package:cobalt/src/errors/cobalt_async_param_error.dart';
import 'package:cobalt/src/errors/cobalt_async_transient_error.dart';
import 'package:cobalt/src/errors/cobalt_decorator_error.dart';
import 'package:cobalt/src/errors/cobalt_hook_error.dart';
import 'package:cobalt/src/errors/cobalt_init_timeout_error.dart';
import 'package:cobalt/src/errors/cobalt_depends_on_error.dart';
import 'package:cobalt/src/errors/cobalt_dispose_error.dart';
import 'package:cobalt/src/errors/cobalt_dispose_failure.dart';
import 'package:cobalt/src/errors/cobalt_dispose_stage.dart';
import 'package:cobalt/src/errors/cobalt_duplicate_registration_error.dart';
import 'package:cobalt/src/errors/cobalt_lazy_async_error.dart';
import 'package:cobalt/src/errors/cobalt_not_parameterized_error.dart';
import 'package:cobalt/src/errors/cobalt_not_ready_error.dart';
import 'package:cobalt/src/errors/cobalt_param_required_error.dart';
import 'package:cobalt/src/errors/cobalt_param_type_error.dart';
import 'package:cobalt/src/errors/cobalt_not_registered_error.dart';
import 'package:cobalt/src/errors/cobalt_override_error.dart';
import 'package:cobalt/src/errors/cobalt_scope_state_error.dart';
import 'package:cobalt/src/errors/cobalt_warm_up_error.dart';
import 'package:cobalt/src/factory/cobalt_async_factory.dart';
import 'package:cobalt/src/factory/cobalt_async_param_factory.dart';
import 'package:cobalt/src/factory/cobalt_described_factory.dart';
import 'package:cobalt/src/factory/cobalt_factory.dart';
import 'package:cobalt/src/factory/cobalt_param_factory.dart';
import 'package:cobalt/src/graph/layered_levels.dart';
import 'package:cobalt/src/hook/cobalt_hook.dart';
import 'package:cobalt/src/hook/cobalt_hook_info.dart';
import 'package:cobalt/src/key/cobalt_key.dart';
import 'package:cobalt/src/lifecycle/cobalt_injectable.dart';
import 'package:cobalt/src/lifecycle/cobalt_resolver.dart';
import 'package:cobalt/src/lifecycle/async_disposable.dart';
import 'package:cobalt/src/lifecycle/disposable.dart';
import 'package:cobalt/src/observer/cobalt_observer.dart';
import 'package:cobalt/src/observer/cobalt_scope_ref.dart';
import 'package:cobalt/src/overrides/cobalt_override.dart';
import 'package:cobalt/src/registration/cobalt_registration.dart';
import 'package:cobalt/src/scope/build_timing.dart';
import 'package:cobalt/src/scope/cobalt_registration_info.dart';
import 'package:cobalt/src/scope/cobalt_registration_kind.dart';
import 'package:cobalt/src/scope/cobalt_scope_state.dart';
import 'package:cobalt/src/scope/resolution_tracker.dart';
import 'package:cobalt_annotations/cobalt_annotations.dart'
    show CobaltEnvironment;
import 'package:meta/meta.dart';

/// A container of registrations with a lifetime of its own.
///
/// Scopes form a tree. A child sees everything its ancestors registered and
/// can shadow any of it; resolution never walks downwards. Disposing a scope
/// disposes its children first, then its own instances in reverse creation
/// order, so nothing is torn down before what depends on it.
///
/// A parent holds its children strongly, which is what makes that ordering
/// guaranteed. The flip side is an explicit ownership contract: whoever
/// creates a scope closes it. A scope dropped without [dispose] leaks, by
/// design — the alternative is a teardown that may silently never run.
///
/// ```dart
/// final app = CobaltScope.root(name: 'app')
///   ..registerLazySingleton<Logger>(const LoggerFactory());
/// await app.init();
///
/// final session = app.push('session');
/// // ... use it ...
/// await session.dispose();
/// ```
final class CobaltScope extends CobaltResolver {
  CobaltScope._(this.name, this.parent, this._tracker, this._observers)
    : depth = parent == null ? 0 : parent.depth + 1;

  /// Creates a detached root scope.
  ///
  /// [name] appears in error messages and when inspecting the tree. The
  /// caller owns the result and must [dispose] it.
  ///
  /// [observers] watch this scope and every scope pushed from it.
  ///
  /// [overrides] are registered first, and the real registration of each of
  /// their keys is then skipped rather than rejected as a duplicate. See
  /// [CobaltOverride].
  factory CobaltScope.root({
    String name = 'root',
    List<CobaltObserver> observers = const [],
    List<CobaltOverride<Object>> overrides = const [],
  }) {
    _assertOverridesAreSound(overrides, name);
    return CobaltScope._(
      name,
      null,
      CobaltResolutionTracker(),
      List.unmodifiable(observers),
    ).._applyOverrides(overrides);
  }

  /// This scope's name, used in diagnostics.
  final String name;

  /// The scope this one was pushed from, or `null` for a root.
  final CobaltScope? parent;

  /// How far below the root this scope sits. `0` for a root.
  final int depth;

  final _children = <CobaltScope>[];
  final _registrations = <CobaltKey, CobaltRegistration>{};
  final _owned = <_OwnedInstance>[];
  final CobaltResolutionTracker _tracker;
  final List<CobaltObserver> _observers;

  Future<void>? _initFuture;
  CobaltScopeState _state = CobaltScopeState.open;
  int _order = 0;

  final _lazyBuilding = <LazyAsyncSingletonRegistration>{};
  Completer<void>? _disposal;

  bool get _closing => _disposal != null;

  bool get _insideTeardown => Zone.current[this] != null;

  final _buildZoneKey = Object();

  bool get _insideAwaitedBuild => Zone.current[_buildZoneKey] != null;

  final _overriddenKeys = <CobaltKey>{};
  final _claimed = <CobaltKey>{};
  final _promised = <CobaltKey>{};
  CobaltEnvironment? _environment;

  final _markers = <Type>{};
  var _applyingOverrides = false;

  final _decorators = <CobaltKey, List<_Decoration>>{};
  final _typeDecorators = <Type, List<_Decoration>>{};

  /// Hooks added here, in the order they were added. Every scope below runs
  /// them too, after its ancestors' and before its own.
  final _hooks = <_Hook>[];

  /// Whether this scope has built anything, so a hook added now would have
  /// missed it.
  var _hasBuilt = false;
  var _decorationOrder = 0;
  final _decorated = <CobaltKey, Object>{};
  final _served = <CobaltKey>{};

  /// Where this scope is in its lifecycle.
  CobaltScopeState get state => _state;

  /// The child scopes currently alive, in the order they were pushed.
  List<CobaltScope> get children => List.unmodifiable(_children);

  /// The outermost scope above this one, or this scope when it is the root.
  CobaltScope get root {
    var current = this;
    for (var parent = current.parent; parent != null; parent = current.parent) {
      current = parent;
    }
    return current;
  }

  /// What this scope registers, in registration order.
  ///
  /// This is what was *declared*, not what exists. A lazy singleton nobody
  /// resolved is indistinguishable here from one that is built, and an async
  /// singleton appears whether or not `init()` has reached it.
  ///
  /// Three more things it deliberately is not. Objects handed to [adopt] have
  /// no key at all, so this is not what teardown will release. One key can
  /// stand for any number of live transients, or none. And nothing records
  /// what a factory will ask for, so this is a list, never a graph.
  ///
  /// Empty after [dispose], which clears the registrations rather than keeping
  /// a tombstone.
  Set<CobaltKey> get keys => Set.unmodifiable(_registrations.keys);

  /// The keys this scope registers from an override rather than from its own
  /// registrations.
  ///
  /// Whether the real registration has been skipped yet is not part of the
  /// answer: an override is in force from the moment the scope exists.
  Set<CobaltKey> get overriddenKeys => Set.unmodifiable(_overriddenKeys);

  /// Every key resolvable from here, mapped to the scope that owns it.
  ///
  /// Nearest wins: a key this scope registers shadows the same key in an
  /// ancestor, exactly as [get] resolves it.
  ///
  /// The owner is the point of the map. A factory is called with the scope
  /// that owns *its* registration, not the scope you asked from, so a key
  /// alone cannot tell you what an override will actually affect.
  Map<CobaltKey, CobaltScope> get visibleKeys {
    final result = <CobaltKey, CobaltScope>{};
    for (CobaltScope? scope = this; scope != null; scope = scope.parent) {
      for (final key in scope._registrations.keys) {
        result.putIfAbsent(key, () => scope!);
      }
    }
    return Map.unmodifiable(result);
  }

  /// What this scope knows about the registration of [key], or null when
  /// nothing registers it.
  ///
  /// Resolves through ancestors like [get] does, so it answers for the scope
  /// the key would actually come from: the decorators and the override it
  /// reports are that scope's.
  ///
  /// For tools. It exists because the alternative, telling a parameterized
  /// registration apart from a broken one by reading an exception message, is
  /// parsing prose.
  ///
  /// Read-only, so it does not throw on a scope being torn down. After
  /// [dispose] this scope registers nothing, and it answers for the ancestors.
  CobaltRegistrationInfo? registrationOf(CobaltKey key) {
    final found = _lookup(key);
    return found?.scope._infoOf(found.registration);
  }

  /// The registrations [builder] makes, in the order it makes them, without
  /// starting anything.
  ///
  /// [builder] runs against a scope of its own that records an eager
  /// registration instead of building it, and is dropped afterwards: nothing
  /// is initialized, disposed or handed out. What a builder does besides
  /// registering, such as constructing a value for `registerSingleton`, it
  /// still does. `CobaltAppScope` compares this with the live root on a hot
  /// reload, to restart the graph only when its registrations changed.
  ///
  /// Throws what [runBuilder] throws for a builder that cannot run.
  static List<CobaltRegistrationInfo> previewRegistrations(
    CobaltScopeBuilder builder,
  ) {
    final probe = CobaltScope._(
      'dry run',
      null,
      CobaltResolutionTracker(),
      const [],
    ).._dryRun = true;
    probe.runBuilder(builder);
    return List.unmodifiable([
      for (final registration in probe._registrations.values)
        probe._infoOf(registration),
    ]);
  }

  /// Set on the scope [previewRegistrations] runs a builder against.
  var _dryRun = false;

  CobaltRegistrationInfo _infoOf(CobaltRegistration registration) {
    final key = registration.key;
    return CobaltRegistrationInfo(
      key: key,
      kind: _kindOf(registration),
      implementation: registration.implementation,
      decorators: List.unmodifiable([
        for (final decoration in _decorationsOf(key) ?? const <_Decoration>[])
          decoration.label,
      ]),
      isOverridden: _overriddenKeys.contains(key),
    );
  }

  static CobaltRegistrationKind _kindOf(CobaltRegistration registration) =>
      switch (registration) {
        SingletonRegistration() => CobaltRegistrationKind.singleton,
        LazySingletonRegistration() => CobaltRegistrationKind.lazySingleton,
        TransientRegistration() => CobaltRegistrationKind.transient,
        AsyncSingletonRegistration() => CobaltRegistrationKind.asyncSingleton,
        LazyAsyncSingletonRegistration() =>
          CobaltRegistrationKind.lazyAsyncSingleton,
        ParamRegistration() => CobaltRegistrationKind.parameterized,
        AsyncParamRegistration() => CobaltRegistrationKind.asyncParameterized,
        AsyncTransientRegistration() => CobaltRegistrationKind.asyncTransient,
      };

  /// The type of everything [adopt] handed to this scope, in the order it
  /// was adopted: the bootstrap steps a start ran, in the common case.
  ///
  /// Empty after [dispose].
  List<Type> get adoptedTypes => List.unmodifiable(_adopted);

  final _adopted = <Type>[];

  static String? _implementationOf(Object factory) =>
      factory is CobaltDescribedFactory ? factory.implementation : null;

  /// The hooks added to this scope itself, in the order they run; empty when
  /// none were.
  ///
  /// A scope below runs these too, after its ancestors' and before its own,
  /// so the whole set for a scope is its ancestors' lists and then this one.
  ///
  /// Empty after [dispose].
  List<CobaltHookInfo> get hooks => List.unmodifiable([
    for (final hook in _hooks)
      CobaltHookInfo(label: hook.label, type: hook.type),
  ]);

  /// What kind of registration [key] has, or null when nothing registers it.
  ///
  /// Experimental: not covered by semantic versioning, so it may change
  /// in a minor release; see Compatibility in the README.
  @experimental
  @Deprecated('Use registrationOf(key)?.kind. Removed in 2.0.')
  CobaltRegistrationKind? debugKindOf(CobaltKey key) =>
      registrationOf(key)?.kind;

  /// The decorators that wrap [key], innermost first; empty when none do.
  ///
  /// Experimental: not covered by semantic versioning, so it may change
  /// in a minor release; see Compatibility in the README.
  @experimental
  @Deprecated('Use registrationOf(key)?.decorators. Removed in 2.0.')
  List<String> debugDecoratorsOf(CobaltKey key) => [
    ...?registrationOf(key)?.decorators,
  ];

  /// The registrations [builder] makes and the kind of each, without
  /// starting anything.
  ///
  /// Experimental: not covered by semantic versioning, so it may change
  /// in a minor release; see Compatibility in the README.
  @experimental
  @Deprecated(
    'Use previewRegistrations(builder), a list of CobaltRegistrationInfo '
    'rather than a map. Removed in 2.0.',
  )
  static Map<CobaltKey, CobaltRegistrationKind> debugRegistrationsOf(
    CobaltScopeBuilder builder,
  ) => {for (final info in previewRegistrations(builder)) info.key: info.kind};

  /// The class the registration of [key] builds, when its factory says; null
  /// when it does not, or when nothing registers [key].
  ///
  /// Experimental: not covered by semantic versioning, so it may change
  /// in a minor release; see Compatibility in the README.
  @experimental
  @Deprecated('Use registrationOf(key)?.implementation. Removed in 2.0.')
  String? debugImplementationOf(CobaltKey key) =>
      registrationOf(key)?.implementation;

  /// What [adopt] handed to this scope, in the order it was adopted, each by
  /// its type.
  ///
  /// Experimental: not covered by semantic versioning, so it may change
  /// in a minor release; see Compatibility in the README.
  @experimental
  @Deprecated(
    'Use adoptedTypes, which lists Type values rather than strings. '
    'Removed in 2.0.',
  )
  List<String> get debugAdopted =>
      List.unmodifiable([for (final type in adoptedTypes) '$type']);

  /// The hooks added to this scope itself, in the order they run, each as
  /// `Label on Type`.
  ///
  /// Experimental: not covered by semantic versioning, so it may change
  /// in a minor release; see Compatibility in the README.
  @experimental
  @Deprecated(
    'Use hooks, which lists CobaltHookInfo rather than strings. '
    'Removed in 2.0.',
  )
  List<String> get debugHooks => [for (final hook in hooks) '$hook'];

  /// Resolves [key] without naming its type, or null when nothing registers it.
  ///
  /// The typed [get] cannot be called from a loop over [keys]: Dart has no way
  /// to turn a `Type` back into a type argument. This is the same resolution,
  /// reached by value instead — which is what lets a tool walk a whole graph.
  ///
  /// Everything [get] throws, this throws: an async singleton before `init()`
  /// raises `CobaltNotReadyError`, a parameterized registration raises
  /// `CobaltError`, a cycle raises `CobaltCycleError`. Check [registrationOf] first
  /// rather than reading those apart afterwards.
  Object? resolveKey(CobaltKey key) {
    _assertUsable();
    final found = _lookup(key);
    if (found == null) return null;
    return found.scope._materialize(found.registration);
  }

  /// [resolveKey] by way of [getAsync]: builds a lazy async registration
  /// that is not built yet, and waits for an `init()` still in progress.
  Future<Object?> resolveKeyAsync(CobaltKey key) async {
    _assertUsable();
    final found = _lookup(key);
    if (found == null) return null;
    return found.scope._resolveAsync(found.registration);
  }

  /// Resolves a parameterized [key] with [param], without naming its types,
  /// by way of [getAsyncWithParam]: builds a parameterized registration, sync
  /// or async, from [param] and waits for it.
  ///
  /// Returns null when nothing registers [key]. Throws `CobaltError` when the
  /// registration is not parameterized, and `CobaltParamTypeError` when [param]
  /// is not what its factory takes.
  Future<Object?> resolveKeyWithParamAsync(CobaltKey key, Object param) {
    _assertUsable();
    final found = _lookup(key);
    if (found == null) return Future.value();
    return found.scope._resolveWithParamAsync(found.registration, param);
  }

  @experimental
  @Deprecated('Use resolveKey. Removed in 2.0.')
  Object? debugResolve(CobaltKey key) => resolveKey(key);

  @experimental
  @Deprecated('Use resolveKeyAsync. Removed in 2.0.')
  Future<Object?> debugResolveAsync(CobaltKey key) => resolveKeyAsync(key);

  /// Resolves a parameterized [key] with [param], without naming its types.
  ///
  /// The key-based twin of [getWithParam], for the same reason [resolveKey]
  /// is the twin of [get]: a walk over [keys] has no type arguments to give.
  ///
  /// Returns null when nothing registers [key]. Throws `CobaltError` when the
  /// registration is not parameterized, and `CobaltParamTypeError` when [param]
  /// is not what its factory takes.
  ///
  /// Experimental: not covered by semantic versioning, so it may change
  /// in a minor release — see Compatibility in the README.
  @experimental
  @Deprecated('Use resolveKeyWithParamAsync. Removed in 2.0.')
  Object? debugResolveWithParam(CobaltKey key, Object param) {
    _assertUsable();
    final found = _lookup(key);
    if (found == null) return null;
    final registration = found.registration;
    if (registration is AsyncParamRegistration) {
      throw CobaltAsyncParamError(key);
    }
    if (registration is! ParamRegistration) {
      throw CobaltNotParameterizedError(key);
    }
    if (!registration.accepts(param)) {
      throw CobaltParamTypeError(
        key,
        registration.paramType,
        param.runtimeType,
      );
    }
    return found.scope._tracker.guard(key, () {
      final timing = BuildTiming.start(
        observed: found.scope._observers.isNotEmpty,
      );
      final instance = timing.during(
        () => registration.factory.create(found.scope, param),
      );
      found.scope._afterCreate(
        instance,
        key,
        kind: CobaltRegistrationKind.parameterized,
        timing: timing,
        retain: false,
      );
      return found.scope._serveFresh(key, instance);
    });
  }

  @experimental
  @Deprecated('Use resolveKeyWithParamAsync. Removed in 2.0.')
  Future<Object?> debugResolveWithParamAsync(CobaltKey key, Object param) =>
      resolveKeyWithParamAsync(key, param);

  /// Renders this scope and everything under it, one line per scope: its
  /// name, its state and how many registrations it has.
  ///
  /// For reading, in diagnostics and test failures, not for parsing: the
  /// shape of the text is not a contract and may change in any release. Read
  /// [children], [state] and [keys] for anything a program decides on.
  String describeTree() => _describe(0).join('\n');

  /// Renders this scope and everything under it, one line per scope.
  ///
  /// Experimental: not covered by semantic versioning, so it may change
  /// in a minor release; see Compatibility in the README.
  @experimental
  @Deprecated('Use describeTree(). Removed in 2.0.')
  String debugDescribeTree() => describeTree();

  List<String> _describe(int indent) => [
    '${'  ' * indent}$name  [${_state.name}]  ${_registrations.length} '
        'registration(s)',
    for (final child in _children) ...child._describe(indent + 1),
  ];

  /// Whether the scope still accepts registrations and resolutions.
  ///
  /// False once teardown has begun, which is what turns later use into an
  /// `CobaltScopeStateError` instead of work against half-cleared state.
  bool get isUsable =>
      _state == CobaltScopeState.open ||
      _state == CobaltScopeState.initializing ||
      _state == CobaltScopeState.active ||
      _state == CobaltScopeState.failed;

  /// Creates a child scope that resolves through this one.
  ///
  /// [observers] are added to the ones inherited from here, and watch this
  /// child and its descendants only — the first thing they see is this scope
  /// being pushed. Without it the list is fixed when the root is built, so
  /// anything that wants to watch one subtree has to be installed at startup
  /// and filter afterwards.
  ///
  /// The child is retained until it is disposed, either directly or as part of
  /// disposing this scope. Use it for anything with a shorter life than the
  /// parent — a session, a screen, a request — and to override a dependency
  /// without touching the parent.
  ///
  /// [overrides] replace registrations the child makes itself, as they do for
  /// [CobaltScope.root]. They cannot reach a key an ancestor owns: its
  /// factories keep resolving from where they are registered.
  CobaltScope push(
    String childName, {
    List<CobaltObserver> observers = const [],
    List<CobaltOverride<Object>> overrides = const [],
  }) {
    _assertUsable();
    _assertOverridesAreSound(overrides, childName);
    final child = CobaltScope._(childName, this, _tracker, [
      ..._observers,
      ...observers,
    ]);
    _children.add(child);
    child._notify((observer) => observer.onScopePushed(child.ref));
    child._applyOverrides(overrides);
    return child;
  }

  /// Pushes a child scope, runs [builder] against it and initializes it.
  ///
  /// The three steps a session or a flow needs, in the order they must run:
  ///
  /// ```dart
  /// final session = await app.open('session', SessionScope(user));
  /// // later
  /// await session.dispose();
  /// ```
  ///
  /// [observers] and [overrides] are as for [push]; [initTimeout] is passed to
  /// [init]. If the builder or init throws, the child is disposed before the
  /// error reaches the caller, so nothing it built is left behind. A failure
  /// of that teardown is reported to observers through `onScopeDisposed` and
  /// not thrown, because the original error is the one to read.
  Future<CobaltScope> open(
    String childName,
    CobaltScopeBuilder builder, {
    List<CobaltObserver> observers = const [],
    List<CobaltOverride<Object>> overrides = const [],
    Duration? initTimeout,
  }) async {
    final child = push(childName, observers: observers, overrides: overrides);
    try {
      child.runBuilder(builder);
      await child.init(timeout: initTimeout);
    } catch (_) {
      await child.dispose().catchError(
        (_) {},
        test: (error) => error is CobaltDisposeError,
      );
      rethrow;
    }
    return child;
  }

  /// Refuses a list of overrides before any scope exists to hold it.
  ///
  /// Checked up front rather than while applying, because a failure halfway
  /// would leave a pushed child in the tree with half its overrides registered
  /// — and a root nobody holds, owning values nobody will close.
  static void _assertOverridesAreSound(
    List<CobaltOverride<Object>> overrides,
    String scopeName,
  ) {
    final seen = <CobaltKey>{};
    for (final override in overrides) {
      if (override.key.type == Object) {
        throw CobaltOverrideError(override.key, scopeName);
      }
      if (!seen.add(override.key)) {
        throw CobaltDuplicateRegistrationError(override.key, scopeName);
      }
    }
  }

  void _applyOverrides(List<CobaltOverride<Object>> overrides) {
    if (overrides.isEmpty) return;
    _applyingOverrides = true;
    try {
      for (final override in overrides) {
        override.applyTo(this);
      }
    } finally {
      _applyingOverrides = false;
    }
  }

  /// Wraps what the registration of [T] in this scope produces.
  ///
  /// Decorators apply in the order they are added, the first innermost, to
  /// whatever the registration hands out — an override included. A retained
  /// registration is decorated once, the first time it is resolved, and
  /// callers share the result; a transient or parameterized one is decorated
  /// every time it is built. The order of [decorate] and the registration
  /// inside a builder does not matter.
  ///
  /// The scope keeps owning the inner instance and closes it once; the
  /// decorator is not closed.
  ///
  /// A key already resolved from this scope throws [CobaltDecoratorError]:
  /// whoever holds it would keep the undecorated instance. A decorator for a
  /// key this scope does not register wraps nothing, and [runBuilder] reports
  /// that once the builder returns, naming the ancestor that owns it.
  ///
  /// [debugLabel] is how [registrationOf] and the inspector name it,
  /// defaulting to the decorator's type. The generator passes the annotated
  /// class, since the type it emits is its own private wrapper.
  void decorate<T extends Object>(
    CobaltDecorator<T> decorator, {
    String? name,
    String? debugLabel,
  }) {
    _assertUsable();
    final key = CobaltKey(T, name: name);
    if (_served.contains(key)) throw CobaltDecoratorError.late(key, this.name);
    (_decorators[key] ??= []).add(
      _Decoration(
        debugLabel ?? '${decorator.runtimeType}',
        (inner, resolver) => decorator.decorate(inner as T, resolver),
        _decorationOrder++,
      ),
    );
  }

  /// Wraps what every registration of [T] in this scope produces, whatever
  /// its name — including one registered after this call.
  ///
  /// For something that belongs to the type rather than to one registration:
  /// logging every named `ApiClient`, a metric around every `Repository`.
  /// It is [decorate] for each of them, and shares one order with [decorate]:
  /// whatever wraps a key applies in the order it was added, the first
  /// innermost, whether it was added for the key or for its type.
  ///
  /// A key of [T] already resolved from this scope throws
  /// [CobaltDecoratorError], as [decorate] does. A scope that registers no
  /// key of [T] wraps nothing, and [runBuilder] reports that once the builder
  /// returns, naming the ancestor that registers the type.
  void decorateAll<T extends Object>(
    CobaltDecorator<T> decorator, {
    String? debugLabel,
  }) {
    _assertUsable();
    for (final key in _served) {
      if (key.type == T) throw CobaltDecoratorError.late(key, name);
    }
    (_typeDecorators[T] ??= []).add(
      _Decoration(
        debugLabel ?? '${decorator.runtimeType}',
        (inner, resolver) => decorator.decorate(inner as T, resolver),
        _decorationOrder++,
      ),
    );
  }

  /// Runs [hook] on every [T] this scope — or any scope below it — builds,
  /// and hands the instance on unchanged.
  ///
  /// For what belongs to a supertype rather than to a registration: every
  /// `Loggable` joining a registry, every `Metered` getting its meter. A
  /// decorator cannot do that: it must return what the registration promised,
  /// and a wrapper of `Loggable` is not the `Api` the `Api` registration
  /// promised. So a hook gets the instance and returns nothing.
  ///
  /// It sees what a factory built — every kind of registration, the
  /// instance before any decorator wraps it — and not a value handed over
  /// ready-made with [registerSingleton]. Hooks run once the instance is
  /// built and taken, before anyone receives it: an ancestor's before this
  /// scope's, each scope's in the order they were added. One that throws
  /// fails the call that asked, as a throwing `@injected` field does: the
  /// instance has been built, and a singleton stays built.
  ///
  /// What the scope keeps comes back through `CobaltHook.onReleased` when the
  /// scope is disposed, before it is closed: innermost hook first, instances
  /// in the reverse of the order they were built, as teardown runs. A
  /// transient is never released by the scope, so never comes back.
  ///
  /// Throws [CobaltHookError] once this scope or one below it has built
  /// anything, since those instances would never pass through it. Add hooks
  /// where the scope is composed.
  void hookAll<T extends Object>(CobaltHook<T> hook, {String? debugLabel}) {
    _assertUsable();
    if (_builtInSubtree) throw CobaltHookError.late(T, name);
    _hooks.add(
      _Hook(
        debugLabel ?? '${hook.runtimeType}',
        T,
        (instance) => instance is T,
        (instance, resolver) => hook.onBuilt(instance as T, resolver),
        (instance) => hook.onReleased(instance as T),
      ),
    );
  }

  bool get _builtInSubtree =>
      _hasBuilt || _children.any((child) => child._builtInSubtree);

  /// The hooks of [scope] and its ancestors that [instance] is for,
  /// outermost first, added to [into] — or null when none are, so a graph
  /// without hooks allocates nothing per build.
  static List<_Hook>? _hooksFor(
    CobaltScope scope,
    Object instance, [
    List<_Hook>? into,
  ]) {
    final parent = scope.parent;
    var found = parent == null ? into : _hooksFor(parent, instance, into);
    for (final hook in scope._hooks) {
      if (hook.matches(instance)) (found ??= []).add(hook);
    }
    return found;
  }

  /// What wraps [key] in this scope, innermost first: the decorators added
  /// for the key and those added for its type, in the order they were added.
  List<_Decoration>? _decorationsOf(CobaltKey key) {
    final exact = _decorators[key];
    final wide = _typeDecorators[key.type];
    if (wide == null) return exact;
    if (exact == null) return wide;
    return [...exact, ...wide]..sort((a, b) => a.order.compareTo(b.order));
  }

  /// The environment this scope was built for, or `null` when nothing said.
  ///
  /// Set with [useEnvironment]; a scope that was not given one reads its
  /// parent's, so a child scope sees the environment its root was built with.
  /// The generated root sets it from the environment it is constructed with,
  /// and a generated child scope builder that is not given an environment
  /// uses this one.
  CobaltEnvironment? get environment => _environment ?? parent?.environment;

  /// Records [environment] as the one this scope and the scopes below it are
  /// built for. See [environment].
  void useEnvironment(CobaltEnvironment environment) {
    _assertUsable();
    _environment = environment;
  }

  /// Says that [T] will be registered in this scope by someone else.
  ///
  /// Registers nothing. The generated container calls it for every type in
  /// `@CobaltScopeRoot(provides: [...])`, which it counts as registered
  /// without seeing who registers it. Once the builder returns, [runBuilder]
  /// reports each promised key that was not registered here to observers
  /// through `onPromiseBroken`, and in debug builds to `dart:developer`'s
  /// log as well.
  void promise<T extends Object>({String? name}) =>
      _promised.add(CobaltKey(T, name: name));

  /// Registers [T] so every resolution builds a new instance.
  ///
  /// The scope does not retain what it builds, so transient instances are the
  /// caller's to dispose.
  void registerTransient<T extends Object>(
    CobaltFactory<T> factory, {
    String? name,
  }) {
    _put(
      TransientRegistration(
        key: CobaltKey(T, name: name),
        order: _order++,
        factory: factory,
        implementation: _implementationOf(factory),
      ),
    );
  }

  @Deprecated('Use registerTransient. Removed in 2.0.')
  void registerFactory<T extends Object>(
    CobaltFactory<T> factory, {
    String? name,
  }) => registerTransient<T>(factory, name: name);

  /// Registers an already-built [value] as the single instance of [T].
  ///
  /// The scope takes ownership immediately: if [value] is disposable it is
  /// torn down with the scope, in registration order relative to everything
  /// else it owns.
  ///
  /// [dispose] closes a [value] whose type implements neither [Disposable] nor
  /// [AsyncDisposable] — a client from another package, say. Without it such a
  /// value is registered but never closed, because the scope has no way to
  /// know how.
  ///
  /// When an override replaces [T], [value] is not registered but is still
  /// owned and closed with the scope: it was built before the scope could say
  /// no, and dropping it would leak whatever it holds. Prefer
  /// [registerEagerSingleton] where the value is expensive to build.
  void registerSingleton<T extends Object>(
    T value, {
    String? name,
    FutureOr<void> Function(T instance)? dispose,
  }) {
    _put(
      SingletonRegistration(
        key: CobaltKey(T, name: name),
        order: _order++,
        value: value,
      ),
    );
    _own(value, teardown: _teardownOf(dispose));
  }

  /// Builds [T] with [factory] now and registers it as the single instance.
  ///
  /// The eager counterpart of [registerLazySingleton]. It differs from
  /// [registerSingleton] in who builds: here the scope does, so the instance
  /// is reported to observers like any other, a failed resolution inside
  /// [factory] names the chain, and an override of [T] means [factory] is
  /// never called at all — where a value handed to [registerSingleton] already
  /// exists before the scope can decide.
  ///
  /// [dispose] closes an instance whose type implements neither [Disposable]
  /// nor [AsyncDisposable].
  void registerEagerSingleton<T extends Object>(
    CobaltFactory<T> factory, {
    String? name,
    FutureOr<void> Function(T instance)? dispose,
  }) {
    final key = CobaltKey(T, name: name);
    if (!_admit(key)) return;
    final order = _order++;
    if (_dryRun) {
      // Recorded, not built: see previewRegistrations.
      _registrations[key] = SingletonRegistration(
        key: key,
        order: order,
        value: const Object(),
        implementation: _implementationOf(factory),
      );
      return;
    }
    final teardown = _teardownOf(dispose);
    final instance = _tracker.guard(key, () {
      final timing = BuildTiming.start(observed: _observers.isNotEmpty);
      final built = timing.during(() => factory.create(this));
      _afterCreate(
        built,
        key,
        kind: CobaltRegistrationKind.singleton,
        timing: timing,
        retain: true,
        teardown: teardown,
      );
      return built;
    });
    _registrations[key] = SingletonRegistration(
      key: key,
      order: order,
      value: instance,
      implementation: _implementationOf(factory),
    );
  }

  /// Registers [T] so the first resolution builds it and later ones reuse it.
  ///
  /// The instance is retained and disposed with the scope. Because it is built
  /// on demand, its position in the teardown order follows when it was
  /// *created*, not when it was registered.
  /// [dispose] closes an instance whose type implements neither [Disposable]
  /// nor [AsyncDisposable].
  void registerLazySingleton<T extends Object>(
    CobaltFactory<T> factory, {
    String? name,
    FutureOr<void> Function(T instance)? dispose,
  }) {
    _put(
      LazySingletonRegistration(
        key: CobaltKey(T, name: name),
        order: _order++,
        factory: factory,
        implementation: _implementationOf(factory),
        teardown: _teardownOf(dispose),
      ),
    );
  }

  /// Registers [T] as a single instance built during [init].
  ///
  /// [dependsOn] declares which other async registrations must finish first.
  /// The graph is sorted into levels: everything in a level runs through
  /// `Future.wait`, and the next level waits for it. A cycle throws
  /// `CobaltCycleError`.
  ///
  /// Resolving [T] before [init] completes throws `CobaltNotReadyError`.
  /// [dispose] closes an instance whose type implements neither [Disposable]
  /// nor [AsyncDisposable].
  void registerAsyncSingleton<T extends Object>(
    CobaltAsyncFactory<T> factory, {
    String? name,
    Set<CobaltKey> dependsOn = const {},
    FutureOr<void> Function(T instance)? dispose,
  }) {
    _assertPhaseOneIsStillOpen(CobaltKey(T, name: name));
    _put(
      AsyncSingletonRegistration(
        key: CobaltKey(T, name: name),
        order: _order++,
        factory: factory,
        implementation: _implementationOf(factory),
        dependsOn: dependsOn,
        teardown: _teardownOf(dispose),
      ),
    );
  }

  /// Registers [T] as a single instance built by the first [getAsync].
  ///
  /// For something expensive that lives as long as this scope but is wanted
  /// by few of the screens under it: nothing is built during [init], so it
  /// costs nothing until someone asks. The instance is retained and disposed
  /// with the scope, in the order it was *created*.
  ///
  /// Unlike [registerAsyncSingleton] this may be called after [init], because
  /// there is no phase to miss. An async singleton cannot name this one in its
  /// `dependsOn` — `init()` has nothing to wait for — and throws
  /// `CobaltDependsOnError` if it does.
  ///
  /// [dispose] closes an instance whose type implements neither [Disposable]
  /// nor [AsyncDisposable].
  void registerLazyAsyncSingleton<T extends Object>(
    CobaltAsyncFactory<T> factory, {
    String? name,
    FutureOr<void> Function(T instance)? dispose,
  }) {
    _put(
      LazyAsyncSingletonRegistration(
        key: CobaltKey(T, name: name),
        order: _order++,
        factory: factory,
        implementation: _implementationOf(factory),
        teardown: _teardownOf(dispose),
      ),
    );
  }

  /// Registers [T] so every [getAsync] builds a new instance asynchronously.
  ///
  /// The async counterpart of [registerTransient]: for something whose
  /// construction awaits I/O and that each caller wants fresh — a query that
  /// opens its own connection, a report assembled on request. The scope does
  /// not retain what it builds, so the caller owns it and closes it.
  ///
  /// Nothing is built during [init], so it may be registered after [init] as
  /// well. An async singleton cannot name it in its `dependsOn` — there is no
  /// single instance for `init()` to wait for — and throws
  /// `CobaltDependsOnError` if it does. A synchronous [get] throws
  /// `CobaltAsyncTransientError`.
  void registerAsyncTransient<T extends Object>(
    CobaltAsyncFactory<T> factory, {
    String? name,
  }) {
    _put(
      AsyncTransientRegistration(
        key: CobaltKey(T, name: name),
        order: _order++,
        factory: factory,
        implementation: _implementationOf(factory),
      ),
    );
  }

  @Deprecated('Use registerAsyncTransient. Removed in 2.0.')
  void registerAsyncFactory<T extends Object>(
    CobaltAsyncFactory<T> factory, {
    String? name,
  }) => registerAsyncTransient<T>(factory, name: name);

  /// Refuses an async registration that phase 1 can no longer build.
  ///
  /// [init] collects what to build once, at its start, and memoizes its own
  /// future — so a registration added at or after that moment is never built
  /// and every resolve of it throws for the rest of the scope's life. That
  /// used to be accepted in silence, and the error it eventually produced said
  /// the key "was requested before init()", which by then was untrue.
  ///
  /// Sync registrations stay allowed at any point: they are built on demand
  /// and have no phase to miss.
  void _assertPhaseOneIsStillOpen(CobaltKey key) {
    if (_state != CobaltScopeState.initializing &&
        _state != CobaltScopeState.active &&
        _state != CobaltScopeState.failed) {
      return;
    }
    throw CobaltScopeStateError(
      'Scope "$name" is $_state, so $key would never be built: init() takes '
      'the async registrations it finds when it starts, and runs once. '
      'Register it before init(), or push a child scope and initialize that.',
    );
  }

  /// Registers [T] as a factory taking a runtime argument of type [P].
  ///
  /// Resolve it with [getWithParam]; a plain [get] throws, because the
  /// container has no value to pass.
  void registerParamFactory<T extends Object, P extends Object>(
    CobaltParamFactory<T, P> factory, {
    String? name,
  }) {
    _put(
      ParamRegistration(
        key: CobaltKey(T, name: name),
        order: _order++,
        factory: factory,
        implementation: _implementationOf(factory),
        paramType: P,
        accepts: (value) => value is P,
      ),
    );
  }

  /// Registers an async [factory] that builds [T] from a [P] the caller
  /// supplies, resolved through [getAsyncWithParam].
  ///
  /// Nothing is built until someone asks, and every call builds a new
  /// instance the scope does not retain — the caller owns it. It has no part
  /// in `init()`, so it may be registered after `init()` as well.
  void registerAsyncParamFactory<T extends Object, P extends Object>(
    CobaltAsyncParamFactory<T, P> factory, {
    String? name,
  }) {
    _put(
      AsyncParamRegistration(
        key: CobaltKey(T, name: name),
        order: _order++,
        factory: factory,
        implementation: _implementationOf(factory),
        paramType: P,
        accepts: (value) => value is P,
      ),
    );
  }

  @override
  bool isRegistered<T extends Object>({String? name}) =>
      _lookup(CobaltKey(T, name: name)) != null;

  @override
  T? getOrNull<T extends Object>({String? name}) {
    _assertUsable();
    final found = _lookup(CobaltKey(T, name: name));
    if (found == null) return null;
    return found.scope._materialize(found.registration) as T;
  }

  @override
  T get<T extends Object>({String? name}) {
    _assertUsable();
    final key = CobaltKey(T, name: name);
    final found = _lookup(key);
    if (found == null) {
      throw _notRegistered(key, resolving: _trail(), whileBuilding: _building);
    }
    return found.scope._materialize(found.registration) as T;
  }

  @override
  Future<T> getAsync<T extends Object>({String? name}) async {
    _assertUsable();
    final key = CobaltKey(T, name: name);
    final found = _lookup(key);
    if (found == null) {
      throw _notRegistered(key, resolving: _trail(), whileBuilding: _building);
    }
    return await found.scope._resolveAsync(found.registration) as T;
  }

  /// Starts building every lazy async registration in [keys] at once, and
  /// completes when all of them have finished.
  ///
  /// For something expensive that should be ready before the screen that
  /// needs it opens, without putting it back on the startup path. Each build
  /// is the one `getAsync` would start — the same instance, built once,
  /// shared with any `getAsync` already waiting — on the scope that owns the
  /// registration.
  ///
  /// Every key is checked before anything is built: one nothing registers is
  /// a `CobaltNotRegisteredError`, and one that is not a lazy async
  /// registration is an [ArgumentError], because there is nothing to build
  /// ahead of time. Builds that fail do not stop the others; once all have
  /// settled they are reported together as a [CobaltWarmUpError].
  Future<void> warmUp(Iterable<CobaltKey> keys) async {
    _assertUsable();
    final targets =
        <({CobaltScope owner, LazyAsyncSingletonRegistration lazy})>[];
    for (final key in keys.toSet()) {
      final found = _lookup(key);
      if (found == null) {
        throw _notRegistered(key);
      }
      final registration = found.registration;
      if (registration is! LazyAsyncSingletonRegistration) {
        throw ArgumentError.value(
          key,
          'keys',
          'is a ${_kindOf(registration).name} registration, not a lazy async one, '
              'so there is nothing to build ahead of time',
        );
      }
      targets.add((owner: found.scope, lazy: registration));
    }

    final failures = <CobaltKey, Object>{};
    final stackTraces = <CobaltKey, StackTrace>{};
    await Future.wait([
      for (final (:owner, :lazy) in targets)
        owner
            ._resolveAsync(lazy)
            .then<void>(
              (_) {},
              onError: (Object error, StackTrace stackTrace) {
                failures[lazy.key] = error;
                stackTraces[lazy.key] = stackTrace;
              },
            ),
    ]);
    if (failures.isEmpty) return;
    throw CobaltWarmUpError(name, {
      for (final (owner: _, :lazy) in targets) lazy.key: ?failures[lazy.key],
    }, stackTraces);
  }

  @override
  Future<List<T>> getAllAsync<T extends Object>() async {
    _assertUsable();
    final seen = <CobaltKey>{};
    final result = <T>[];
    for (CobaltScope? scope = this; scope != null; scope = scope.parent) {
      for (final registration in scope._registrations.values.toList()) {
        if (registration.key.type != T) continue;
        if (!seen.add(registration.key)) continue;
        result.add(await scope._resolveAsync(registration) as T);
      }
    }
    return result;
  }

  @override
  T getWithParam<T extends Object, P extends Object>(P param, {String? name}) {
    _assertUsable();
    final key = CobaltKey(T, name: name);
    final found = _lookup(key);
    if (found == null) {
      throw _notRegistered(key, resolving: _trail(), whileBuilding: _building);
    }
    final registration = found.registration;
    if (registration is AsyncParamRegistration) {
      throw CobaltAsyncParamError(key);
    }
    if (registration is! ParamRegistration) {
      throw CobaltNotParameterizedError(key);
    }
    if (!registration.accepts(param)) {
      throw CobaltParamTypeError(
        key,
        registration.paramType,
        param.runtimeType,
      );
    }
    return found.scope._tracker.guard(key, () {
      final timing = BuildTiming.start(
        observed: found.scope._observers.isNotEmpty,
      );
      final instance = timing.during(
        () => registration.factory.create(found.scope, param),
      );
      found.scope._afterCreate(
        instance,
        key,
        kind: CobaltRegistrationKind.parameterized,
        timing: timing,
        retain: false,
      );
      return found.scope._serveFresh(key, instance) as T;
    });
  }

  @override
  Future<T> getAsyncWithParam<T extends Object, P extends Object>(
    P param, {
    String? name,
  }) async {
    _assertUsable();
    final key = CobaltKey(T, name: name);
    final found = _lookup(key);
    if (found == null) {
      throw _notRegistered(key, resolving: _trail(), whileBuilding: _building);
    }
    return await found.scope._resolveWithParamAsync(found.registration, param)
        as T;
  }

  @override
  List<T> getAll<T extends Object>() {
    _assertUsable();
    final seen = <CobaltKey>{};
    final result = <T>[];
    for (CobaltScope? scope = this; scope != null; scope = scope.parent) {
      // No sort: `_registrations` is insertion-ordered and `_put` only ever
      // inserts — a duplicate key throws — so iterating it is already
      // ascending `order`. Sorting a copy of the matches said the same thing
      // at the cost of a list per call.
      for (final registration in scope._registrations.values) {
        if (registration.key.type != T) continue;
        if (!seen.add(registration.key)) continue;
        result.add(scope._materialize(registration) as T);
      }
    }
    return result;
  }

  /// Builds every async singleton registered in this scope.
  ///
  /// Safe to call more than once and from several places at once: the work
  /// runs exactly once and every caller awaits the same future. Returns
  /// immediately for a scope that is already active.
  ///
  /// If it throws, the scope stays usable enough to be disposed, and whatever
  /// was built before the failure is still torn down.
  ///
  /// [timeout] bounds the whole of it. Past it, init throws
  /// [CobaltInitTimeoutError] naming every async singleton not yet built,
  /// and observers hear `onScopeInitFailed` as for an initializer that threw.
  /// A future cannot be cancelled, so builds in flight run to the end; each
  /// is released the moment it arrives, and no later level starts. Only the
  /// call that starts init sets it — a second caller awaits the same run.
  Future<void> init({Duration? timeout}) {
    final pending = _initFuture;
    if (pending != null) return pending;
    if (_state == CobaltScopeState.active) return Future<void>.value();
    _assertUsable();
    return _initFuture = _run(timeout).onError<Object>((error, stackTrace) {
      if (_state == CobaltScopeState.initializing) {
        _state = CobaltScopeState.failed;
      }
      Error.throwWithStackTrace(error, stackTrace);
    });
  }

  /// Set once init() has given up on the builds still in flight.
  var _initAbandoned = false;

  /// Rejects a `dependsOn` that names something phase 1 cannot wait for.
  ///
  /// An edge to a key outside this scope's async registrations used to be
  /// dropped without a word, so the declaration read as an ordering guarantee
  /// that was never in force. There are three ways to be outside that set and
  /// only one of them is innocent:
  ///
  /// - nothing registers the key at all — a mistake, and the loudest kind;
  /// - something registers it, but not as an async singleton — the wait is
  ///   meaningless, because a registration without an async build has nothing
  ///   to finish;
  /// - an ancestor registers it as an async singleton — legitimate, and still
  ///   dropped: a parent's phase 1 is its own, and a child pushed onto a live
  ///   parent finds it already built.
  void _assertDependsOnCanBeWaitedFor(
    List<AsyncSingletonRegistration> pending,
    Map<CobaltKey, AsyncSingletonRegistration> byKey,
  ) {
    for (final registration in pending) {
      for (final dependency in registration.dependsOn) {
        if (byKey.containsKey(dependency)) continue;
        final found = _lookup(dependency);
        if (found != null && found.scope._overriddenKeys.contains(dependency)) {
          continue;
        }
        if (found == null) {
          throw CobaltDependsOnError(
            registration.key,
            dependency,
            reason: 'nothing registers',
          );
        }
        if (found.registration is LazyAsyncSingletonRegistration) {
          throw CobaltDependsOnError(
            registration.key,
            dependency,
            reason:
                'is a lazy async registration, built by the first getAsync '
                'rather than by init()',
          );
        }
        if (found.registration is AsyncTransientRegistration) {
          throw CobaltDependsOnError(
            registration.key,
            dependency,
            reason:
                'is an async factory, built anew by every getAsync rather '
                'than once by init()',
          );
        }
        if (found.registration is! AsyncSingletonRegistration) {
          throw CobaltDependsOnError(
            registration.key,
            dependency,
            reason: 'is registered but not as an async singleton',
          );
        }
      }
    }
  }

  Future<void> _run(Duration? timeout) async {
    _state = CobaltScopeState.initializing;

    final pending =
        _registrations.values.whereType<AsyncSingletonRegistration>().toList()
          ..sort((a, b) => a.order.compareTo(b.order));

    if (pending.isNotEmpty) {
      final byKey = {for (final r in pending) r.key: r};
      _assertDependsOnCanBeWaitedFor(pending, byKey);
      final levels = sortIntoLevels<AsyncSingletonRegistration>(
        pending,
        (r) => [for (final dep in r.dependsOn) ?byKey[dep]],
        labelOf: (r) => r.key.toString(),
      );

      final building = Stopwatch()..start();
      _notify((observer) => observer.onScopeInitStarted(ref, levels.length));
      try {
        final levelsBuilt = _buildLevels(levels);
        await (timeout == null
            ? levelsBuilt
            : levelsBuilt.timeout(
                timeout,
                onTimeout: () {
                  _initAbandoned = true;
                  throw CobaltInitTimeoutError(name, timeout, [
                    for (final registration in pending)
                      if (!registration.isReady) registration.key,
                  ]);
                },
              ));
      } catch (error, stackTrace) {
        _notify(
          (observer) => observer.onScopeInitFailed(ref, error, stackTrace),
        );
        rethrow;
      }
      _notify(
        (observer) => observer.onScopeInitCompleted(ref, building.elapsed),
      );
    }

    if (_state == CobaltScopeState.initializing) {
      _state = CobaltScopeState.active;
    }
  }

  /// Ties [instance]'s lifetime to this scope without registering it.
  ///
  /// The scope disposes it along with everything else it owns, in the same
  /// reverse-creation order, but nothing can resolve it — use this for objects
  /// that belong to the scope's lifetime yet are not dependencies. Bootstrap
  /// steps are the built-in case: they run before any container exists, so
  /// they cannot be registered, but whatever they opened still has to be
  /// closed.
  ///
  /// Objects that implement neither [Disposable] nor [AsyncDisposable] are
  /// returned unchanged and not retained, since there would be nothing to do
  /// with them at teardown — unless [dispose] says what to do, in which case
  /// they are retained and it is called.
  ///
  /// Returns [instance], so it can be adopted inline.
  T adopt<T extends Object>(
    T instance, {
    FutureOr<void> Function(T instance)? dispose,
  }) {
    _assertUsable();
    _own(instance, teardown: _teardownOf(dispose));
    _adopted.add(instance.runtimeType);
    return instance;
  }

  /// The budget [dispose] uses when the caller does not pass one.
  static const defaultDisposeTimeout = Duration(seconds: 30);

  /// Tears the scope down and detaches it from its parent.
  ///
  /// Children go first, in reverse push order, then this scope's own
  /// instances in reverse creation order. `AsyncDisposable.dispose` is
  /// awaited before moving on, so ordering holds even when teardown does I/O.
  ///
  /// Idempotent, and safe to call while [init] is still running — it waits for
  /// it, so nothing that init built escapes teardown. After this the scope is
  /// permanently unusable. A second call, and a parent closing a child that is
  /// already closing, waits for the teardown in progress and completes without
  /// an error: only the call that started it throws [CobaltDisposeError], and
  /// only its [timeout] counts. A call made from inside that teardown — an
  /// `AsyncDisposable.dispose` or an observer — returns at once rather than
  /// wait for itself, and so does one made from a build that teardown waits
  /// for: an async singleton of [init] or a lazy async singleton of this
  /// scope.
  ///
  /// Teardown is best-effort. A step that throws, or that runs past the
  /// deadline, is recorded and the remaining steps still run, so one broken
  /// object cannot strand everything registered after it. [timeout] is a
  /// deadline for the whole teardown rather than per step, so this returns
  /// within roughly that long however many objects are involved.
  ///
  /// The scope always reaches [CobaltScopeState.disposed]. If anything went
  /// wrong, [CobaltDisposeError] is thrown afterwards listing every failure.
  /// Timed-out steps were abandoned, not cancelled — Dart cannot cancel a
  /// future — which is why they are reported rather than ignored.
  ///
  /// An `init()` still running when this is called is waited for. If it
  /// *threw*, that is not a teardown failure and does not make this throw on
  /// its own — the error belongs to whoever called `init()` and was already
  /// delivered there. It is still recorded, tagged
  /// [CobaltDisposeStage.awaitingInit], so that when teardown does fail the
  /// report says the scope was only half-built. If instead the wait ran past
  /// the deadline, that is teardown failing to finish, and it is reported like
  /// any other overrun.
  Future<void> dispose({Duration timeout = defaultDisposeTimeout}) {
    final running = _disposal;
    if (running != null) {
      return _insideTeardown || _insideAwaitedBuild
          ? Future<void>.value()
          : running.future;
    }
    final disposal = _disposal = Completer<void>();
    return runZoned(
      () => _tearDown(timeout),
      zoneValues: {this: true},
    ).whenComplete(disposal.complete);
  }

  Future<void> _closeUnderParent(Duration left) {
    final running = _disposal;
    if (running == null) return dispose(timeout: left);
    if (_insideTeardown) return Future<void>.value();
    return running.future.timeout(left);
  }

  Future<void> _tearDown(Duration timeout) async {
    final elapsed = Stopwatch()..start();
    final failures = <CobaltDisposeFailure>[];

    Duration remaining() => timeout - elapsed.elapsed;

    Future<void> within(
      String label,
      Future<void> Function() step, {
      CobaltDisposeStage stage = CobaltDisposeStage.releasing,
    }) async {
      final left = remaining();
      if (left <= Duration.zero) {
        failures.add(
          CobaltDisposeFailure(
            label,
            TimeoutException('the teardown deadline had already passed'),
            StackTrace.current,
            stage: stage,
          ),
        );
        return;
      }
      try {
        await step().timeout(left);
      } catch (error, stackTrace) {
        failures.add(
          CobaltDisposeFailure(label, error, stackTrace, stage: stage),
        );
      }
    }

    final pendingInit = _initFuture;
    if (pendingInit != null) {
      // Awaiting this future makes Cobalt its error listener, which would
      // suppress the unhandled-error report Dart makes for an init() nobody
      // awaited. The failure is recorded instead of dropped, tagged so a
      // caller that already handled it can tell it apart from teardown.
      await within(
        'init',
        () => pendingInit,
        stage: CobaltDisposeStage.awaitingInit,
      );
    }

    for (final building in _lazyBuilding.toList(growable: false)) {
      final inFlight = building.inFlight;
      if (inFlight == null) continue;
      await within(
        '${building.key} (lazy build)',
        () => inFlight,
        stage: CobaltDisposeStage.awaitingLazyBuild,
      );
    }

    _state = CobaltScopeState.disposing;
    _notify((observer) => observer.onScopeDisposeStarted(ref));

    for (final child in _children.reversed.toList(growable: false)) {
      try {
        await child._closeUnderParent(remaining());
      } on CobaltDisposeError catch (error) {
        failures.addAll([
          for (final failure in error.failures)
            CobaltDisposeFailure(
              '${child.name}/${failure.label}',
              failure.error,
              failure.stackTrace,
              stage: failure.stage,
            ),
        ]);
      } catch (error, stackTrace) {
        failures.add(
          CobaltDisposeFailure('${child.name}/dispose', error, stackTrace),
        );
      }
    }
    _children.clear();

    for (final owned in _owned.reversed.toList(growable: false)) {
      final instance = owned.instance;
      final label = '${instance.runtimeType}.dispose';

      // Innermost first — the reverse of the order they saw it built — and
      // while the instance is still open, so a registry can let go of it.
      final hooks = owned.hooks;
      if (hooks != null) {
        for (final hook in hooks.reversed) {
          try {
            hook.release(instance);
          } catch (error, stackTrace) {
            failures.add(
              CobaltDisposeFailure(
                '${hook.label}.onReleased(${instance.runtimeType})',
                error,
                stackTrace,
              ),
            );
          }
        }
      }

      final teardown = owned.teardown;
      if (teardown != null) {
        final before = failures.length;
        await within(label, () async => teardown(instance));
        if (failures.length == before) {
          _notify(
            (observer) =>
                observer.onInstanceDisposed(ref, '${instance.runtimeType}'),
          );
        }
        continue;
      }

      switch (instance) {
        case AsyncDisposable():
          final before = failures.length;
          await within(label, instance.dispose);
          if (failures.length == before) {
            _notify(
              (observer) =>
                  observer.onInstanceDisposed(ref, '${instance.runtimeType}'),
            );
          }
        case Disposable():
          try {
            instance.dispose();
            _notify(
              (observer) =>
                  observer.onInstanceDisposed(ref, '${instance.runtimeType}'),
            );
          } catch (error, stackTrace) {
            failures.add(CobaltDisposeFailure(label, error, stackTrace));
          }
      }
    }

    _owned.clear();
    _registrations.clear();
    _decorators.clear();
    _typeDecorators.clear();
    _hooks.clear();
    _adopted.clear();
    _decorated.clear();
    _initFuture = null;
    parent?._children.remove(this);
    _state = CobaltScopeState.disposed;

    // An init that threw belongs to whoever called init(); an init that ran
    // past the deadline is teardown failing to finish its own wait.
    _notify(
      (observer) => observer.onScopeDisposed(
        ref,
        elapsed.elapsed,
        List.unmodifiable(failures),
      ),
    );

    final couldNotRelease = failures.any(
      (failure) => !failure.isBuildFailure || failure.isTimeout,
    );
    if (couldNotRelease) {
      throw CobaltDisposeError(name, failures);
    }
  }

  void _put(CobaltRegistration registration) {
    if (_admit(registration.key)) {
      _registrations[registration.key] = registration;
    }
  }

  /// Whether a registration of [key] should go in, or be skipped because an
  /// override already holds it.
  ///
  /// A key claimed once is a key registered once: registering it a second time
  /// is the duplicate it would have been without the override.
  bool _admit(CobaltKey key) {
    _assertUsable();
    if (!_applyingOverrides && _overriddenKeys.contains(key)) {
      if (!_claimed.add(key)) {
        throw CobaltDuplicateRegistrationError(key, name);
      }
      _notify((observer) => observer.onRegistrationOverridden(ref, key));
      return false;
    }
    if (_registrations.containsKey(key)) {
      throw CobaltDuplicateRegistrationError(key, name);
    }
    if (_applyingOverrides) _overriddenKeys.add(key);
    return true;
  }

  CobaltNotRegisteredError _notRegistered(
    CobaltKey key, {
    List<CobaltKey> resolving = const [],
    bool whileBuilding = false,
  }) {
    final above = Set<CobaltScope>.identity();
    for (CobaltScope? scope = this; scope != null; scope = scope.parent) {
      above.add(scope);
    }
    final elsewhere = <String>[];
    void visit(CobaltScope scope) {
      if (elsewhere.length == 3) return;
      if (!above.contains(scope) &&
          scope.keys.contains(key) &&
          !elsewhere.contains(scope.name)) {
        elsewhere.add(scope.name);
      }
      for (final child in scope.children) {
        visit(child);
      }
    }

    visit(root);
    final sameType = [
      for (final visible in visibleKeys.keys)
        if (visible.type == key.type && visible.name != key.name) visible,
    ]..sort((a, b) => '$a'.compareTo('$b'));
    return CobaltNotRegisteredError(
      key,
      name,
      resolving: resolving,
      whileBuilding: whileBuilding,
      registeredElsewhere: elsewhere,
      sameType: sameType,
    );
  }

  ({CobaltScope scope, CobaltRegistration registration})? _lookup(
    CobaltKey key,
  ) {
    for (CobaltScope? scope = this; scope != null; scope = scope.parent) {
      final registration = scope._registrations[key];
      if (registration != null) {
        return (scope: scope, registration: registration);
      }
    }
    return null;
  }

  Object _materialize(CobaltRegistration registration) {
    switch (registration) {
      case SingletonRegistration():
        return _serve(registration.key, registration.value);

      case TransientRegistration():
        return _tracker.guard(registration.key, () {
          final timing = BuildTiming.start(observed: _observers.isNotEmpty);
          final instance = timing.during(
            () => registration.factory.create(this),
          );
          _afterCreate(
            instance,
            registration.key,
            kind: CobaltRegistrationKind.transient,
            timing: timing,
            retain: false,
          );
          return _serveFresh(registration.key, instance);
        });

      case LazySingletonRegistration():
        final existing =
            registration.instance ??
            _tracker.guard<Object>(registration.key, () {
              final timing = BuildTiming.start(observed: _observers.isNotEmpty);
              final instance = timing.during(
                () => registration.factory.create(this),
              );
              registration.instance = instance;
              _afterCreate(
                instance,
                registration.key,
                kind: CobaltRegistrationKind.lazySingleton,
                timing: timing,
                retain: true,
                teardown: registration.teardown,
                uncache: () => registration.instance = null,
              );
              return instance;
            });
        return _serve(registration.key, existing);

      case AsyncSingletonRegistration():
        final existing = registration.instance;
        if (existing == null || !registration.isReady) {
          throw CobaltNotReadyError(registration.key, resolving: _trail());
        }
        return _serve(registration.key, existing);

      case LazyAsyncSingletonRegistration():
        final existing = registration.instance;
        if (existing != null) return _serve(registration.key, existing);
        throw CobaltLazyAsyncError(registration.key, resolving: _trail());

      case ParamRegistration():
        throw CobaltParamRequiredError(registration.key);

      case AsyncParamRegistration():
        throw CobaltParamRequiredError(registration.key, isAsync: true);

      case AsyncTransientRegistration():
        throw CobaltAsyncTransientError(registration.key, resolving: _trail());
    }
  }

  /// [_materialize] for [getAsync]: builds a lazy async registration or an
  /// async transient, and waits for an async singleton `init()` is still
  /// building.
  ///
  /// An async transient builds inside the lazy chain, like an async
  /// parameterized one, so a build that asks through its own awaits for the
  /// key it is building fails as a cycle instead of waiting forever.
  Future<Object> _resolveAsync(CobaltRegistration registration) async {
    switch (registration) {
      case LazyAsyncSingletonRegistration():
        return _serve(registration.key, await _buildLazy(registration));

      case AsyncSingletonRegistration():
        final existing = registration.instance;
        if (existing != null && registration.isReady) {
          return _serve(registration.key, existing);
        }
        final pending = _initFuture;
        if (pending == null ||
            identical(CobaltResolutionTracker.phaseOneOwner, this)) {
          throw CobaltNotReadyError(registration.key, resolving: _trail());
        }
        await pending;
        final built = registration.instance;
        if (built != null && registration.isReady) {
          return _serve(registration.key, built);
        }
        throw CobaltNotReadyError(registration.key, resolving: _trail());

      case AsyncTransientRegistration():
        final key = registration.key;
        final timing = BuildTiming.start(observed: _observers.isNotEmpty);
        final instance = await CobaltResolutionTracker.guardLazy(
          key,
          () => timing.during(() => registration.factory.create(this)),
          zoneValues: timing.zoneValues,
        );
        _afterCreate(
          instance,
          key,
          kind: CobaltRegistrationKind.asyncTransient,
          timing: timing,
          retain: false,
        );
        return _serveFresh(key, instance);

      case SingletonRegistration() ||
          LazySingletonRegistration() ||
          TransientRegistration() ||
          ParamRegistration() ||
          AsyncParamRegistration():
        return _materialize(registration);
    }
  }

  /// Builds a parameterized [registration] from [param] on this scope, its
  /// owner — awaiting the factory when it is async.
  ///
  /// An async build runs inside the lazy chain, so one that asks, through its
  /// own awaits, for the key it is building fails as a cycle instead of
  /// waiting forever.
  Future<Object> _resolveWithParamAsync(
    CobaltRegistration registration,
    Object param,
  ) async {
    final key = registration.key;
    switch (registration) {
      case ParamRegistration():
        if (!registration.accepts(param)) {
          throw CobaltParamTypeError(
            key,
            registration.paramType,
            param.runtimeType,
          );
        }
        return _tracker.guard(key, () {
          final timing = BuildTiming.start(observed: _observers.isNotEmpty);
          final instance = timing.during(
            () => registration.factory.create(this, param),
          );
          _afterCreate(
            instance,
            key,
            kind: CobaltRegistrationKind.parameterized,
            timing: timing,
            retain: false,
          );
          return _serveFresh(key, instance);
        });

      case AsyncParamRegistration():
        if (!registration.accepts(param)) {
          throw CobaltParamTypeError(
            key,
            registration.paramType,
            param.runtimeType,
          );
        }
        final timing = BuildTiming.start(observed: _observers.isNotEmpty);
        final instance = await CobaltResolutionTracker.guardLazy(
          key,
          () => timing.during(() => registration.factory.create(this, param)),
          zoneValues: timing.zoneValues,
        );
        _afterCreate(
          instance,
          key,
          kind: CobaltRegistrationKind.asyncParameterized,
          timing: timing,
          retain: false,
        );
        return _serveFresh(key, instance);

      case SingletonRegistration() ||
          LazySingletonRegistration() ||
          TransientRegistration() ||
          AsyncSingletonRegistration() ||
          LazyAsyncSingletonRegistration() ||
          AsyncTransientRegistration():
        throw CobaltNotParameterizedError(key);
    }
  }

  /// Builds [registration] once, however many callers ask at the same time.
  ///
  /// Every concurrent caller awaits the one future in flight. A build that
  /// fails is not cached: the next call starts a fresh one.
  ///
  /// The build is marked in flight before the factory is called, because an
  /// async factory runs synchronously up to its first `await`: a chain that
  /// closes on itself in that stretch has to find the key already building.
  Future<Object> _buildLazy(LazyAsyncSingletonRegistration registration) {
    final existing = registration.instance;
    if (existing != null) return Future.value(existing);

    final inFlight = registration.inFlight;
    if (inFlight != null) {
      if (CobaltResolutionTracker.lazyChain.contains(registration.key)) {
        return CobaltResolutionTracker.guardLazy(
          registration.key,
          () => inFlight,
        );
      }
      return inFlight;
    }

    if (_closing || !isUsable) {
      return Future.error(
        CobaltScopeStateError(
          'Scope "$name" is being disposed, so ${registration.key} will not '
          'be built.',
        ),
      );
    }

    final completer = Completer<Object>();
    final build = completer.future;
    registration.inFlight = build;
    _lazyBuilding.add(registration);
    build.then(
      (_) => _settleLazy(registration, build),
      onError: (Object _) => _settleLazy(registration, build),
    );

    final timing = BuildTiming.start(observed: _observers.isNotEmpty);
    CobaltResolutionTracker.guardLazy(
      registration.key,
      () async {
        final instance = await timing.during(
          () => registration.factory.create(this),
        );
        if (_state == CobaltScopeState.disposing ||
            _state == CobaltScopeState.disposed) {
          try {
            await _releaseLate(instance, registration.teardown);
          } catch (error, stackTrace) {
            Zone.current.handleUncaughtError(error, stackTrace);
          }
          throw CobaltScopeStateError(
            'Scope "$name" was disposed while ${registration.key} was being '
            'built. The instance was closed as soon as it arrived.',
          );
        }
        registration.instance = instance;
        _afterCreate(
          instance,
          registration.key,
          kind: CobaltRegistrationKind.lazyAsyncSingleton,
          timing: timing,
          retain: true,
          teardown: registration.teardown,
          uncache: () => registration.instance = null,
        );
        return instance;
      },
      zoneValues: {...timing.zoneValues, _buildZoneKey: true},
    ).then(completer.complete, onError: completer.completeError);

    return build;
  }

  void _settleLazy(
    LazyAsyncSingletonRegistration registration,
    Future<Object> build,
  ) {
    if (identical(registration.inFlight, build)) registration.inFlight = null;
    _lazyBuilding.remove(registration);
  }

  /// Closes an instance that finished building after its scope was torn down.
  static Future<void> _releaseLate(
    Object instance,
    CobaltTeardown? teardown,
  ) async {
    if (teardown != null) {
      await teardown(instance);
      return;
    }
    switch (instance) {
      case AsyncDisposable():
        await instance.dispose();
      case Disposable():
        instance.dispose();
    }
  }

  /// What is being built, outermost first: the lazy async builds that led
  /// here, then the synchronous chain below them.
  List<CobaltKey> _trail() => [
    ...CobaltResolutionTracker.lazyChain,
    ..._tracker.chain,
  ];

  /// Builds [levels] one after another, each level's registrations at once,
  /// and stops before a level once init() has given up.
  Future<void> _buildLevels(
    List<List<AsyncSingletonRegistration>> levels,
  ) async {
    for (final level in levels) {
      if (_initAbandoned) return;
      await Future.wait([for (final r in level) _createAsync(r)]);
    }
  }

  Future<void> _createAsync(AsyncSingletonRegistration registration) async {
    final timing = BuildTiming.start(observed: _observers.isNotEmpty);
    final instance = await CobaltResolutionTracker.inPhaseOne(
      this,
      () => timing.during(() => registration.factory.create(this)),
      zoneValues: {...timing.zoneValues, _buildZoneKey: true},
    );
    if (_initAbandoned) {
      // init() already failed for want of this: nobody will be handed
      // it, and the scope is being or has been torn down without it.
      try {
        await _releaseLate(instance, registration.teardown);
      } catch (error, stackTrace) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
      return;
    }
    registration.instance = instance;
    registration.isReady = true;
    _afterCreate(
      instance,
      registration.key,
      kind: CobaltRegistrationKind.asyncSingleton,
      timing: timing,
      retain: true,
      teardown: registration.teardown,
      uncache: () {
        registration.instance = null;
        registration.isReady = false;
      },
    );
  }

  /// Hands out a retained instance, decorated once and shared from then on.
  Object _serve(CobaltKey key, Object inner) {
    _served.add(key);
    final decorations = _decorationsOf(key);
    if (decorations == null) return inner;
    return _decorated[key] ??= _tracker.guard(
      key,
      () => _applyDecorations(decorations, inner),
    );
  }

  /// Hands out an instance built for this one call, decorated on its own.
  ///
  /// Called inside the build's own guard, which already holds [key].
  Object _serveFresh(CobaltKey key, Object inner) {
    _served.add(key);
    final decorations = _decorationsOf(key);
    if (decorations == null) return inner;
    return _applyDecorations(decorations, inner);
  }

  Object _applyDecorations(List<_Decoration> decorations, Object inner) {
    var current = inner;
    for (final decoration in decorations) {
      current = decoration.apply(current, this);
    }
    return current;
  }

  /// [watch] was started just before the factory was called; it is read
  /// after `@injected` fields are filled, which is part of the build.
  void _afterCreate(
    Object instance,
    CobaltKey key, {
    required CobaltRegistrationKind kind,
    required BuildTiming timing,
    required bool retain,
    CobaltTeardown? teardown,
    void Function()? uncache,
  }) {
    if (instance is CobaltInjectable) {
      _inject(
        instance,
        key,
        kind: kind,
        timing: timing,
        retain: retain,
        teardown: teardown,
        uncache: uncache,
      );
    }
    timing.stop();
    final hooks = _hooksFor(this, instance);
    if (retain) _own(instance, teardown: teardown, hooks: hooks);
    _announce(key, kind: kind, timing: timing, retain: retain);
    _hasBuilt = true;
    if (hooks != null) {
      for (final hook in hooks) {
        hook.run(instance, this);
      }
    }
  }

  void _inject(
    CobaltInjectable instance,
    CobaltKey key, {
    required CobaltRegistrationKind kind,
    required BuildTiming timing,
    required bool retain,
    CobaltTeardown? teardown,
    void Function()? uncache,
  }) {
    try {
      timing.during(() => instance.onInject(this));
    } catch (_) {
      uncache?.call();
      if (retain) {
        timing.stop();
        _own(instance, teardown: teardown);
        _announce(key, kind: kind, timing: timing, retain: true);
      }
      rethrow;
    }
  }

  void _announce(
    CobaltKey key, {
    required CobaltRegistrationKind kind,
    required BuildTiming timing,
    required bool retain,
  }) {
    final took = timing.took;
    final self = timing.self;
    _notify(
      (observer) =>
          observer.onInstanceCreated(ref, key, kind: kind, retained: retain),
    );
    _notify((observer) => observer.onInstanceSelfTime(ref, key, self));
    _notify(
      (observer) => observer.onInstanceBuilt(
        ref,
        key,
        kind: kind,
        retained: retain,
        took: took,
      ),
    );
  }

  /// Erases the caller's typed callback down to what a registration can hold.
  ///
  /// The cast is safe: the callback only ever reaches the instance registered
  /// under its own `T`.
  static CobaltTeardown? _teardownOf<T extends Object>(
    FutureOr<void> Function(T instance)? dispose,
  ) => dispose == null ? null : (instance) => dispose(instance as T);

  /// Keeps [instance] for teardown when there is anything to do then: close
  /// it, or tell [hooks] it is going.
  void _own(Object instance, {CobaltTeardown? teardown, List<_Hook>? hooks}) {
    if (teardown != null ||
        hooks != null ||
        instance is Disposable ||
        instance is AsyncDisposable) {
      _owned.add(_OwnedInstance(instance, teardown, hooks));
    }
  }

  /// Whether a builder is running against this scope right now.
  ///
  /// Only [runBuilder] sets it, and only for the length of the outermost call:
  /// a builder run from inside another leaves it set. It exists so a failed
  /// resolution can tell "not registered yet" from "not registered": inside
  /// the window the registration may be three lines below, outside it there is
  /// nothing to add. The scope state cannot answer this —
  /// it is `open` during composition and `open` afterwards, and a test scope
  /// that never calls init() stays `open` for its whole life.
  var _building = false;

  /// Runs [builder] against this scope.
  ///
  /// Prefer this to calling `builder.build(scope)` yourself: what it adds is
  /// the window above, and with it the diagnostic that tells a reader their
  /// eager registration ran before the one it needed.
  ///
  /// It also checks, once [builder] returns, that every override handed to
  /// this scope replaced something, and throws [CobaltOverrideError] naming
  /// the first that did not. A builder run from inside another is checked
  /// together with the outermost one, once that returns.
  void runBuilder(CobaltScopeBuilder builder) {
    if (builder is CobaltChildScopeBuilder) _placeChild(builder);
    final outermost = !_building;
    _building = true;
    try {
      builder.build(this);
    } finally {
      if (outermost) _building = false;
    }
    if (!outermost) return;
    _assertOverridesClaimed();
    _assertDecoratorsOwned();
    _reportBrokenPromises();
  }

  void _placeChild(CobaltChildScopeBuilder builder) {
    _markers.add(builder.marker);
    final declared = builder.parent;
    if (declared == null) return;
    for (var above = parent; above != null; above = above.parent) {
      if (above._markers.contains(declared)) return;
    }
    _notify(
      (observer) => observer.onScopeParentMismatch(
        ref,
        marker: builder.marker,
        declaredParent: declared,
      ),
    );
    assert(() {
      developer.log(
        'Scope "$name" was built for ${builder.marker}, which is declared to '
        'open under $declared, but no scope above it was built for '
        '$declared. Open it under that scope, or change parent: in its '
        '@CobaltChildScope.',
        name: 'cobalt',
        level: 900,
      );
      return true;
    }());
  }

  void _reportBrokenPromises() {
    for (final key in _promised) {
      if (_registrations.containsKey(key)) continue;
      _notify((observer) => observer.onPromiseBroken(ref, key));
      assert(() {
        developer.log(
          '$key was promised to scope "$name" through provides, but nothing '
          'in that scope registered it. Register it in the builder that wraps '
          'the generated one, or take it out of provides.',
          name: 'cobalt',
          level: 900,
        );
        return true;
      }());
    }
  }

  void _assertDecoratorsOwned() {
    for (final key in _decorators.keys) {
      if (_registrations.containsKey(key)) continue;
      throw CobaltDecoratorError.notOwned(
        key,
        name,
        owner: parent?._lookup(key)?.scope.name,
      );
    }
    for (final type in _typeDecorators.keys) {
      if (_registrations.keys.any((key) => key.type == type)) continue;
      String? owner;
      for (var scope = parent; scope != null; scope = scope.parent) {
        if (scope._registrations.keys.any((key) => key.type == type)) {
          owner = scope.name;
          break;
        }
      }
      throw CobaltDecoratorError.notOwnedType(type, name, owner: owner);
    }
  }

  void _assertOverridesClaimed() {
    for (final key in _overriddenKeys) {
      if (_claimed.contains(key)) continue;
      throw CobaltOverrideError(
        key,
        name,
        owner: parent?._lookup(key)?.scope.name,
      );
    }
  }

  /// How this scope is described to a [CobaltObserver].
  CobaltScopeRef get ref =>
      CobaltScopeRef(name: name, depth: depth, parentName: parent?.name);

  /// Runs [event] on every observer, swallowing anything it throws.
  ///
  /// Watching must not be able to break the graph being watched, and there is
  /// nowhere to report an observer's own failure to — reporting is the thing
  /// that just failed.
  void _notify(void Function(CobaltObserver observer) event) {
    if (_observers.isEmpty) return;
    for (final observer in _observers) {
      try {
        event(observer);
      } catch (_) {
        // Deliberately ignored; see above.
      }
    }
  }

  void _assertUsable() {
    if (!isUsable) {
      throw CobaltScopeStateError(
        'Scope "$name" is $_state and cannot be used.',
      );
    }
  }

  @override
  String toString() => 'CobaltScope($name, $_state)';
}

/// A hook with its type erased to what a scope can store.
class _Hook {
  _Hook(this.label, this.type, this.matches, this.run, this.release);

  final String label;

  /// What it runs on.
  final Type type;

  /// Whether an instance is of the hook's type.
  final bool Function(Object instance) matches;

  final void Function(Object instance, CobaltResolver resolver) run;

  final void Function(Object instance) release;
}

/// A decorator with its type erased to what a scope can store.
class _Decoration {
  _Decoration(this.label, this.apply, this.order);

  final String label;
  final Object Function(Object inner, CobaltResolver resolver) apply;

  /// When it was added in its scope, so the decorators of a key and of its
  /// type apply in one order.
  final int order;
}

/// An instance the scope owns, with whatever closes it.
///
/// [teardown] is null for the common case, where the instance says how to
/// close itself by implementing [Disposable] or [AsyncDisposable].
class _OwnedInstance {
  _OwnedInstance(this.instance, this.teardown, this.hooks);

  final Object instance;
  final CobaltTeardown? teardown;

  /// The hooks it passed through when it was built, outermost first; told
  /// before it is closed. Null when none did.
  final List<_Hook>? hooks;
}
