// ignore_for_file: deprecated_member_use_from_same_package

import 'package:cobalt/cobalt.dart';
import 'package:cobalt_test/cobalt_test.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  setUp(resetLogs);

  group('the deprecated read-only members', () {
    test('answer what the stable API answers', () {
      final root = cobaltTestRoot()
        ..registerLazySingleton<Logger>(const _DescribedLoggerFactory())
        ..decorate<Logger>(FnDecorator((inner, _) => inner), debugLabel: 'Kept')
        ..hookAll<Logger>(FnHook((_, _) {}), debugLabel: 'Seen')
        ..adopt(Greeting('hi'));
      final child = root.push('child');
      const key = CobaltKey(Logger);

      expect(child.debugKindOf(key), child.registrationOf(key)!.kind);
      expect(child.debugDecoratorsOf(key), ['Kept']);
      expect(child.debugImplementationOf(key), 'DescribedLogger');
      expect(root.debugAdopted, ['Greeting']);
      expect(root.debugHooks, ['Seen on Logger']);
      expect(root.debugDescribeTree(), root.describeTree());
    });

    test('answer null or empty for a key nothing registers', () {
      final scope = cobaltTestRoot();
      const key = CobaltKey(Logger);

      expect(scope.debugKindOf(key), isNull);
      expect(scope.debugDecoratorsOf(key), isEmpty);
      expect(scope.debugImplementationOf(key), isNull);
    });

    test('debugRegistrationsOf maps each previewed key to its kind', () {
      expect(
        CobaltScope.debugRegistrationsOf(
          _Graph(
            (scope) => scope
              ..registerLazySingleton<Logger>(const LoggerFactory())
              ..registerFactory<ApiClient>(const ApiClientFactory()),
          ),
        ),
        {
          const CobaltKey(Logger): Kind.lazySingleton,
          const CobaltKey(ApiClient): Kind.transient,
        },
      );
    });
  });

  group('the deprecated registration and resolution names', () {
    test('registerFactory registers a transient', () {
      final scope = cobaltTestRoot()
        ..registerFactory<Logger>(const LoggerFactory());

      expect(
        scope.registrationOf(const CobaltKey(Logger))?.kind,
        Kind.transient,
      );
      expect(scope.get<Logger>(), isNot(same(scope.get<Logger>())));
    });

    test('registerAsyncFactory registers an async transient', () async {
      final scope = cobaltTestRoot()
        ..registerAsyncFactory<SlowService>(const SlowFactory('report', 0));

      expect(
        scope.registrationOf(const CobaltKey(SlowService))?.kind,
        Kind.asyncTransient,
      );
      expect(
        await scope.getAsync<SlowService>(),
        isNot(same(await scope.getAsync<SlowService>())),
      );
    });

    test('debugResolve and debugResolveAsync resolve as resolveKey', () async {
      final scope = cobaltTestRoot()
        ..registerLazySingleton<Logger>(const LoggerFactory());
      const key = CobaltKey(Logger);

      expect(scope.debugResolve(key), same(scope.resolveKey(key)));
      expect(await scope.debugResolveAsync(key), same(scope.get<Logger>()));
    });

    test(
      'debugResolveWithParamAsync resolves as resolveKeyWithParamAsync',
      () async {
        final scope = cobaltTestRoot()
          ..registerAsyncParamFactory<Greeting, String>(
            AsyncFnParamFactory((_, name) async => Greeting(name)),
          );

        final greeting = await scope.debugResolveWithParamAsync(
          const CobaltKey(Greeting),
          'ada',
        );

        expect(greeting, isA<Greeting>().having((g) => g.text, 'text', 'ada'));
      },
    );

    test('debugResolveWithParam builds a sync parameterized registration', () {
      final scope = cobaltTestRoot()
        ..registerParamFactory<Greeting, String>(
          FnParamFactory((_, name) => Greeting(name)),
        );

      expect(
        scope.debugResolveWithParam(const CobaltKey(Greeting), 'ada'),
        isA<Greeting>().having((g) => g.text, 'text', 'ada'),
      );
    });

    test('debugResolveWithParam refuses an async parameterized one', () {
      final scope = cobaltTestRoot()
        ..registerAsyncParamFactory<Greeting, String>(
          AsyncFnParamFactory((_, name) async => Greeting(name)),
        );

      expect(
        () => scope.debugResolveWithParam(const CobaltKey(Greeting), 'ada'),
        throwsA(isA<CobaltAsyncParamError>()),
      );
    });
  });
}

typedef Kind = CobaltRegistrationKind;

final class _DescribedLoggerFactory
    implements CobaltFactory<Logger>, CobaltDescribedFactory {
  const _DescribedLoggerFactory();

  @override
  String get implementation => 'DescribedLogger';

  @override
  Logger create(CobaltResolver resolver) => Logger();
}

final class _Graph implements CobaltScopeBuilder {
  const _Graph(this.build_);
  final void Function(CobaltScope scope) build_;

  @override
  void build(CobaltScope scope) => build_(scope);
}
