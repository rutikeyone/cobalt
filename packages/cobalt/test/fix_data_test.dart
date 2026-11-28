@Tags(['repo'])
library;

import 'dart:io';

import 'package:test/test.dart';

const _throughCobalt = '''
import 'package:cobalt/cobalt.dart';

Future<void> build(
  CobaltScope scope,
  CobaltKey key,
  CobaltFactory<Object> make,
  CobaltAsyncFactory<Object> load,
) async {
  scope.registerFactory<Object>(make);
  scope.registerAsyncFactory<Object>(load, name: 'load');
  scope.debugResolve(key);
  await scope.debugResolveAsync(key);
  await scope.debugResolveWithParamAsync(key, 1);
  scope.debugDescribeTree();
}
''';

const _throughCobaltFixed = '''
import 'package:cobalt/cobalt.dart';

Future<void> build(
  CobaltScope scope,
  CobaltKey key,
  CobaltFactory<Object> make,
  CobaltAsyncFactory<Object> load,
) async {
  scope.registerTransient<Object>(make);
  scope.registerAsyncTransient<Object>(load, name: 'load');
  scope.resolveKey(key);
  await scope.resolveKeyAsync(key);
  await scope.resolveKeyWithParamAsync(key, 1);
  scope.describeTree();
}
''';

const _throughFlutter = '''
import 'package:cobalt_flutter/cobalt_flutter.dart';

void build(
  CobaltScope scope,
  CobaltFactory<Object> make,
  CobaltAsyncFactory<Object> load,
) {
  scope
    ..registerFactory<Object>(make)
    ..registerLazySingleton<Object>(make, name: 'kept')
    ..registerAsyncFactory<Object>(load, name: 'load');
}
''';

const _throughFlutterFixed = '''
import 'package:cobalt_flutter/cobalt_flutter.dart';

void build(
  CobaltScope scope,
  CobaltFactory<Object> make,
  CobaltAsyncFactory<Object> load,
) {
  scope
    ..registerTransient<Object>(make)
    ..registerLazySingleton<Object>(make, name: 'kept')
    ..registerAsyncTransient<Object>(load, name: 'load');
}
''';

const _throughGoRouter = '''
import 'package:cobalt_go_router/cobalt_go_router.dart';
import 'package:go_router/go_router.dart';

RouteBase flow(CobaltFactory<Object> make) => cobaltShellRoute(
  name: 'flow',
  scope: (_) => Flow(make),
  routes: [GoRoute(path: '/flow', builder: (_, _) => throw UnimplementedError())],
);

final class Flow implements CobaltScopeBuilder {
  const Flow(this.make);

  final CobaltFactory<Object> make;

  @override
  void build(CobaltScope scope) => scope.registerFactory<Object>(make);
}
''';

const _throughGoRouterFixed = '''
import 'package:cobalt_go_router/cobalt_go_router.dart';
import 'package:go_router/go_router.dart';

RouteBase flow(CobaltFactory<Object> make) => CobaltShellRoute(
  name: 'flow',
  scope: (_) => Flow(make),
  routes: [GoRoute(path: '/flow', builder: (_, _) => throw UnimplementedError())],
);

final class Flow implements CobaltScopeBuilder {
  const Flow(this.make);

  final CobaltFactory<Object> make;

  @override
  void build(CobaltScope scope) => scope.registerTransient<Object>(make);
}
''';

void main() {
  late Directory consumer;
  late ProcessResult fix;

  String fixed(String file) =>
      File('${consumer.path}/lib/$file').readAsStringSync();

  setUpAll(() {
    consumer = Directory.systemTemp.createTempSync('fix_data_test');
    final packages = Directory.current.parent.path;
    File('${consumer.path}/pubspec.yaml').writeAsStringSync('''
name: fix_data_consumer
publish_to: none
environment:
  sdk: ^3.10.0
dependencies:
  cobalt: any
  cobalt_flutter: any
  cobalt_go_router: any
  flutter:
    sdk: flutter
  go_router: any
dependency_overrides:
  cobalt:
    path: $packages/cobalt
  cobalt_annotations:
    path: $packages/cobalt_annotations
  cobalt_flutter:
    path: $packages/cobalt_flutter
  cobalt_go_router:
    path: $packages/cobalt_go_router
''');
    Directory('${consumer.path}/lib').createSync();
    for (final MapEntry(:key, :value) in {
      'through_cobalt.dart': _throughCobalt,
      'through_flutter.dart': _throughFlutter,
      'through_go_router.dart': _throughGoRouter,
    }.entries) {
      File('${consumer.path}/lib/$key').writeAsStringSync(value);
    }

    final get = Process.runSync('flutter', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: consumer.path);
    expect(get.exitCode, 0, reason: '${get.stdout}${get.stderr}');
    fix = Process.runSync(Platform.resolvedExecutable, [
      'fix',
      '--apply',
    ], workingDirectory: consumer.path);
  });
  tearDownAll(() => consumer.deleteSync(recursive: true));

  test('dart fix applies', () {
    expect(fix.exitCode, 0, reason: '${fix.stdout}${fix.stderr}');
  });

  test('renames what package:cobalt deprecated in favour of new names', () {
    expect(fixed('through_cobalt.dart'), _throughCobaltFixed);
  });

  test('renames inside a cascade, imported through cobalt_flutter', () {
    expect(fixed('through_flutter.dart'), _throughFlutterFixed);
  });

  test('turns cobaltShellRoute into the CobaltShellRoute constructor', () {
    expect(fixed('through_go_router.dart'), _throughGoRouterFixed);
  });
}
