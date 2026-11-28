## 1.10.0

- No code changes in this package. 1.10.0 adds `registerTransient`,
  `resolveKey` and a `failed` scope state in `cobalt`, and deprecates the
  names 2.0 removes; `dart fix --apply` renames `registerFactory`,
  `registerAsyncFactory`, three `debugResolve*` methods and
  `debugDescribeTree`.

## 1.9.3

- No code changes in this package. 1.9.3 fixes scope teardown and failed
  builds in `cobalt`, and screen scopes that outlived a session in
  `cobalt_flutter`.

## 1.9.2

- No code changes in this package. No pictures on pub.dev: search shows no
  thumbnail.

## 1.9.1

- No code changes in this package. The icon is gone from the screenshots on
  pub.dev.

## 1.9.0

- No code changes in this package. The description on pub.dev lists what
  the annotations cover today: registrations, child scopes, modules,
  decorators, environments and startup steps.
- The Cobalt icon is the first screenshot on pub.dev.

## 1.8.0

- No code changes in this package. The documentation of
  `CobaltChildScope.parent` says what is checked when the scope opens.

## 1.7.0

- No code changes in this package. Republished in lockstep with 1.7.0:
  a widget-tree hint in `cobalt_flutter`, a lint rule for reads that always
  throw, generated names without `$`, `CobaltStartupObserver`, a Mermaid
  copy in the inspector, and decorators in child scopes.

## 1.6.0

- No code changes in this package. Republished in lockstep with 1.6.0:
  child scopes in the lint plugin, `openForTest` in `cobalt_test`, a
  reminder about a forgotten bootstrap in `cobalt_flutter`, and record
  names without `$` in `cobalt_generator`.

## 1.5.0

- `@CobaltChildScope` declares a scope shorter than the app, whose builder
  the generator writes: the marker `Session` gives `SessionScope`, and each
  parameter of the marker's constructor is registered in it as a value.
  `parent` names the child scope it opens under, `provides` what is
  registered in it by hand.
- `scope:` on `@CobaltInject` and `@CobaltInit` puts a registration into a
  child scope.

## 1.4.0

- No code changes in this package. Republished in lockstep with 1.4.0:
  constructor defaults, `exposeAs` with `instantiations` and `CobaltRoot`
  in `cobalt_generator`, build time without dependencies in `cobalt` and
  `cobalt_inspector`, and recipes in the docs.

## 1.3.0

- No code changes in this package. Republished in lockstep with 1.3.0:
  `cobalt_generator` supports `@injected` fields on generic classes, and
  `cobalt_lint` checks the instantiations of a generic class.

## 1.2.0

- `CobaltInject.instantiations`: a generic class lists the instantiations
  it registers, as in `@CobaltInject(instantiations: [Cache<Note>,
  Cache<Tag>])`, one registration each. Read by `cobalt_generator` 1.2.0.

## 1.1.1

- No code changes in this package. Republished in lockstep with 1.1.1:
  a shorter README with a Quick start, `examples/hello` as the smallest
  app, `docs/OVERVIEW.md` for everything the README no longer holds, and
  `docs/TROUBLESHOOTING.md`, one entry per error.

## 1.1.0

- No code changes in this package. Republished in lockstep with 1.1.0, which
  adds Korean to the inspector and to the documentation.

## 1.0.0

- The API is stable: from here on, only a major release breaks it — see
  Compatibility in the README. No code changes in this package since 0.9.0;
  coming from an older 0.x, MIGRATION lists what to change.

## 0.9.0

- No code changes. `@CobaltHookAll`'s documentation shows a hook as
  `final class … extends CobaltHook<T>`, as `cobalt` 0.9.0 requires.

## 0.8.0

- `@CobaltHookAll` / `@cobaltHookAll`: adds the annotated `CobaltHook<T>` to
  the generated root scope, with `order` among several.

## 0.7.0

- No code changes in this package. Republished in lockstep with 0.7.0, which
  makes `CobaltResolver` a base class (breaking), adds getters to
  `CobaltRegistrationKind` and lets the inspector open on a chosen tab — see
  `cobalt`'s changelog.

## 0.6.0

- No code changes in this package. Republished in lockstep with 0.6.0, which
  adds build times to observers and the inspector, a graph snapshot in
  `cobalt_test` and a lint rule — see `cobalt`'s changelog.

## 0.5.0

- `@CobaltDecorates(Target, allNames: true)` wraps every registration of
  `Target`, whatever its name. It cannot be combined with `name:`.
- `@cobaltTransient` (or `lifetime: CobaltLifetime.transient`) next to
  `@CobaltInit`, and on a module member returning a `Future`, now means an
  async transient built by every `getAsync`. It used to be ignored.

## 0.4.0

- `@CobaltParam` on an `@CobaltInit` class makes it an async parameterized
  factory, built by each `getAsyncWithParam`. It used to be refused.

## 0.3.0

- `@CobaltDecorates(Target, {name, order})`: the generated form of
  `CobaltScope.decorate`. The class implements `Target` and takes the wrapped
  instance in its constructor; `order` says which of several wraps which.

## 0.2.1

- No code changes in this package. Republished in lockstep with the toolchain
  packages, which now accept analyzer 13 and 14 — see `cobalt_generator`'s
  changelog.

## 0.2.0

- `@CobaltInit(lazy: true)`, and the shorthand `@cobaltLazyInit`: the class is
  built by the first `getAsync` instead of during `scope.init()`.
- `@CobaltInject(lazyInit: true)` — the same for a `@CobaltModule` member
  returning a `Future`.

## 0.1.2

- No code changes in this package. Republished in lockstep with a
  packaging fix in `cobalt` 0.1.2 (a stray file removed from its
  archive) — see its changelog. A fix in one package still ships as a
  patch for all fifteen, because publishing a subset is what lets the
  set drift.

## 0.1.1

- No code changes in this package. Republished in lockstep with the fix
  in `cobalt_lint` 0.1.1 — see its changelog. Lockstep is the whole
  versioning policy: a fix in one package still ships as a patch for all
  fifteen, because publishing a subset is what lets the set drift.

## 0.1.0

- An optional `@CobaltParam` parameter is refused: the record the call site
  passes carries no defaults, so the default could never be used.
- `@CobaltParam` marks a constructor parameter the call site supplies rather
  than the graph.
- Initial release.
- Annotations shared by the generator and the lint plugin, with no runtime and
  no analyzer dependency: `@CobaltInject` (plus the `@cobaltInject` /
  `@cobaltSingleton` / `@cobaltTransient` shorthands), `@Injected`, `@Named`,
  `@CobaltBootstrap`, `@CobaltInit`, `@CobaltScopeRoot` and `@CobaltEnvironment`.
- `CobaltEnvironment.matches` lives here rather than in the runtime: it is pure
  logic over strings, and both generated and hand-written code need it.
- `@CobaltScopeRoot(provides: [...])` and `CobaltProvided` declare registrations
  the generator cannot see, so its completeness check does not report them
  missing.
- `@CobaltModule` marks a class whose members register types the package does
  not own, and `@CobaltInject` gained `dispose` for closing them.
