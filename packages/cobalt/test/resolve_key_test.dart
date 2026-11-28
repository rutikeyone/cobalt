import 'package:cobalt/cobalt.dart';
import 'package:cobalt_test/cobalt_test.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  setUp(resetLogs);

  group('resolveKey', () {
    test('builds the same instance the typed get would', () {
      final scope = cobaltTestRoot()
        ..registerLazySingleton<Logger>(const LoggerFactory());

      expect(
        scope.resolveKey(const CobaltKey(Logger)),
        same(scope.get<Logger>()),
      );
    });

    test('is null for a key nothing registers', () {
      expect(cobaltTestRoot().resolveKey(const CobaltKey(Logger)), isNull);
    });

    test('throws what get throws for an async singleton before init', () {
      final scope = cobaltTestRoot()
        ..registerAsyncSingleton<SlowService>(const SlowFactory('db', 0));

      expect(
        () => scope.resolveKey(const CobaltKey(SlowService)),
        throwsA(isA<CobaltNotReadyError>()),
      );
    });

    test('throws for a parameterized registration', () {
      final scope = cobaltTestRoot()
        ..registerParamFactory<PropertyTarget, String>(
          const TargetByNameFactory(),
        );

      expect(
        () => scope.resolveKey(const CobaltKey(PropertyTarget)),
        throwsA(isA<CobaltError>()),
      );
    });
  });

  group('resolveKeyWithParamAsync', () {
    test('builds a synchronous parameterized registration', () async {
      final scope = cobaltTestRoot()
        ..registerParamFactory<Greeting, String>(const GreetingFactory());

      expect(
        await scope.resolveKeyWithParamAsync(const CobaltKey(Greeting), 'ada'),
        isA<Greeting>().having((g) => g.text, 'text', 'hi ada'),
      );
    });

    test('refuses a parameter of the wrong type', () {
      final scope = cobaltTestRoot()
        ..registerParamFactory<Greeting, String>(const GreetingFactory());

      expect(
        scope.resolveKeyWithParamAsync(const CobaltKey(Greeting), 7),
        throwsA(isA<CobaltParamTypeError>()),
      );
    });

    test('refuses a registration that takes no parameter', () {
      final scope = cobaltTestRoot()
        ..registerLazySingleton<Logger>(const LoggerFactory());

      expect(
        scope.resolveKeyWithParamAsync(const CobaltKey(Logger), 'ada'),
        throwsA(isA<CobaltNotParameterizedError>()),
      );
    });
  });
}

class TargetByNameFactory
    implements CobaltParamFactory<PropertyTarget, String> {
  const TargetByNameFactory();

  @override
  PropertyTarget create(CobaltResolver resolver, String param) =>
      PropertyTarget();
}
