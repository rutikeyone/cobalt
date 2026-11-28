// GENERATED CODE - DO NOT MODIFY BY HAND

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:async' as _i687;
import 'dart:math' as _i407;

import 'package:cobalt/cobalt.dart' as _i573;
import 'package:codegen_basics/counter_bloc.dart' as _i1015;
import 'package:codegen_basics/greeting.dart' as _i767;
import 'package:codegen_basics/leaderboard.dart' as _i761;
import 'package:codegen_basics/platform_module.dart' as _i122;
import 'package:codegen_basics/services.dart' as _i700;
import 'package:codegen_basics/tracked_repository.dart' as _i421;

typedef GreetingArgs = ({String name, bool loud});
@Deprecated('Use GreetingArgs. Removed in 2.0.')
typedef $GreetingArgs = GreetingArgs;

final class _PlatformModuleEventsFactory
    implements
        _i573.CobaltFactory<_i687.StreamController<String>>,
        _i573.CobaltDescribedFactory {
  const _PlatformModuleEventsFactory();

  @override
  String get implementation => 'StreamController';

  @override
  _i687.StreamController<String> create(_i573.CobaltResolver resolver) =>
      const _i122.PlatformModule().events();
}

final class _PlatformModuleRandomFactory
    implements _i573.CobaltFactory<_i407.Random>, _i573.CobaltDescribedFactory {
  const _PlatformModuleRandomFactory();

  @override
  String get implementation => 'Random';

  @override
  _i407.Random create(_i573.CobaltResolver resolver) =>
      const _i122.PlatformModule().random;
}

final class _CounterBlocFactory
    implements
        _i573.CobaltFactory<_i1015.CounterBloc>,
        _i573.CobaltDescribedFactory {
  const _CounterBlocFactory();

  @override
  String get implementation => 'CounterBloc';

  @override
  _i1015.CounterBloc create(_i573.CobaltResolver resolver) =>
      _i1015.CounterBloc();
}

final class _GreetingFactory
    implements
        _i573.CobaltParamFactory<_i767.Greeting, GreetingArgs>,
        _i573.CobaltDescribedFactory {
  const _GreetingFactory();

  @override
  String get implementation => 'Greeting';

  @override
  _i767.Greeting create(_i573.CobaltResolver resolver, GreetingArgs args) =>
      _i767.Greeting(
        resolver.get<_i700.Config>(),
        name: args.name,
        loud: args.loud,
      );
}

final class _LeaderboardFactory
    implements
        _i573.CobaltAsyncFactory<_i761.Leaderboard>,
        _i573.CobaltDescribedFactory {
  const _LeaderboardFactory();

  @override
  String get implementation => 'Leaderboard';

  @override
  _i687.Future<_i761.Leaderboard> create(_i573.CobaltResolver resolver) async {
    final instance = _i761.Leaderboard(resolver.get<_i700.Repository>());
    await instance.init();
    return instance;
  }
}

final class _ConfigFactory
    implements _i573.CobaltFactory<_i700.Config>, _i573.CobaltDescribedFactory {
  const _ConfigFactory();

  @override
  String get implementation => 'Config';

  @override
  _i700.Config create(_i573.CobaltResolver resolver) => _i700.Config();
}

final class _RepositoryFactory
    implements
        _i573.CobaltFactory<_i700.Repository>,
        _i573.CobaltDescribedFactory {
  const _RepositoryFactory();

  @override
  String get implementation => 'Repository';

  @override
  _i700.Repository create(_i573.CobaltResolver resolver) =>
      _i700.Repository(resolver.get<_i700.Config>());
}

final class _TelemetryFactory
    implements
        _i573.CobaltFactory<_i700.Telemetry>,
        _i573.CobaltDescribedFactory {
  const _TelemetryFactory();

  @override
  String get implementation => 'Telemetry';

  @override
  _i700.Telemetry create(_i573.CobaltResolver resolver) => _i700.Telemetry();
}

final class _TrackedRepositoryDecorator
    implements _i573.CobaltDecorator<_i700.Repository> {
  const _TrackedRepositoryDecorator();

  @override
  _i700.Repository decorate(
    _i700.Repository inner,
    _i573.CobaltResolver resolver,
  ) => _i421.TrackedRepository(inner);
}

final class CobaltRoot extends _i573.CobaltRootBuilder {
  const CobaltRoot();

  @override
  String get name => cobaltRootScopeName;

  @override
  void build(_i573.CobaltScope scope) {
    scope.registerLazySingleton<_i687.StreamController<String>>(
      const _PlatformModuleEventsFactory(),
      dispose: _i122.closeEvents,
    );
    scope.registerLazySingleton<_i407.Random>(
      const _PlatformModuleRandomFactory(),
    );
    scope.registerLazySingleton<_i700.Config>(const _ConfigFactory());
    scope.registerLazySingleton<_i700.Telemetry>(const _TelemetryFactory());
    scope.registerParamFactory<_i767.Greeting, GreetingArgs>(
      const _GreetingFactory(),
    );
    scope.registerLazySingleton<_i700.Repository>(const _RepositoryFactory());
    scope.registerTransient<_i1015.CounterBloc>(const _CounterBlocFactory());
    scope.registerLazyAsyncSingleton<_i761.Leaderboard>(
      const _LeaderboardFactory(),
    );
    scope.decorate<_i700.Repository>(
      const _TrackedRepositoryDecorator(),
      debugLabel: 'TrackedRepository',
    );
  }
}

@Deprecated('Use CobaltRoot. Removed in 2.0.')
typedef $CobaltRootScope = CobaltRoot;
const String cobaltRootScopeName = 'root';
@Deprecated('Use cobaltRootScopeName. Removed in 2.0.')
const String $cobaltRootScopeName = cobaltRootScopeName;
_i687.Future<_i573.CobaltScope> startCobalt({
  List<_i573.CobaltOverride<Object>> overrides = const [],
  Duration? initTimeout,
}) => _i573.CobaltApplication.start(
  root: const CobaltRoot(),
  rootName: cobaltRootScopeName,
  overrides: overrides,
  initTimeout: initTimeout,
);
@Deprecated('Use startCobalt. Removed in 2.0.')
_i687.Future<_i573.CobaltScope> $startCobalt({
  List<_i573.CobaltOverride<Object>> overrides = const [],
  Duration? initTimeout,
}) => startCobalt(overrides: overrides, initTimeout: initTimeout);
