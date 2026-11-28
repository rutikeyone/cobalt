import 'package:cobalt_analyzer/cobalt_analyzer.dart';
import 'package:cobalt_generator/src/emitters/cobalt_factory_names.dart';
import 'package:cobalt_generator/src/emitters/cobalt_references.dart';
import 'package:code_builder/code_builder.dart';

class RootScopeEmitter {
  const RootScopeEmitter();

  /// [hooks] are added first, in the order given, so an eager registration
  /// already passes through them. [decorators] come in the order they are
  /// applied, the innermost first, and are added after every registration.
  Class emit(
    List<CobaltInjectableClass> ordered,
    CobaltFactoryNames names, {
    required bool usesEnvironments,
    bool hasBootstrap = false,
    bool bootstrapUsesEnvironments = false,
    List<CobaltDecoratorClass> decorators = const [],
    List<CobaltHookClass> hooks = const [],
    List<CobaltProvidedRef> promises = const [],
  }) {
    final takesEnvironment = usesEnvironments || bootstrapUsesEnvironments;
    return Class(
      (b) => b
        ..name = 'CobaltRoot'
        ..modifier = ClassModifier.final$
        ..extend = cobaltRef('CobaltRootBuilder')
        ..constructors.add(
          Constructor(
            (c) => c
              ..constant = true
              ..optionalParameters.addAll([
                if (takesEnvironment)
                  Parameter(
                    (p) => p
                      ..name = 'environment'
                      ..named = true
                      ..toThis = true
                      ..defaultTo = defaultEnvironment.code,
                  ),
              ]),
          ),
        )
        ..fields.addAll([
          if (takesEnvironment)
            Field(
              (f) => f
                ..name = 'environment'
                ..modifier = FieldModifier.final$
                ..type = cobaltRef('CobaltEnvironment'),
            ),
        ])
        ..methods.addAll([
          Method(
            (m) => m
              ..name = 'name'
              ..annotations.add(refer('override'))
              ..type = MethodType.getter
              ..returns = refer('String', 'dart:core')
              ..lambda = true
              ..body = refer('cobaltRootScopeName').code,
          ),
          if (hasBootstrap)
            Method(
              (m) => m
                ..name = 'hasBootstrap'
                ..annotations.add(refer('override'))
                ..type = MethodType.getter
                ..returns = refer('bool', 'dart:core')
                ..lambda = true
                ..body = literalTrue.code,
            ),
          if (hasBootstrap)
            Method(
              (m) => m
                ..name = 'bootstrap'
                ..annotations.add(refer('override'))
                ..returns = TypeReference(
                  (t) => t
                    ..symbol = 'List'
                    ..url = 'dart:core'
                    ..types.add(cobaltRef('CobaltBootstrapStep')),
                )
                ..lambda = true
                ..body = bootstrapUsesEnvironments
                    ? refer(
                        'cobaltBootstrapSteps',
                      ).call([refer('environment')]).code
                    : refer('cobaltBootstrapSteps').code,
            ),
          Method(
            (m) => m
              ..name = 'build'
              ..annotations.add(refer('override'))
              ..returns = refer('void')
              ..requiredParameters.add(
                Parameter(
                  (p) => p
                    ..name = 'scope'
                    ..type = cobaltRef('CobaltScope'),
                ),
              )
              ..body = Block.of([
                if (takesEnvironment)
                  refer('scope').property('useEnvironment').call([
                    refer('environment'),
                  ]).statement,
                for (final entry in promises) promise(entry),
                for (final hook in hooks)
                  guardedBy(hook.environments, _hook(hook)),
                for (final declaration in ordered)
                  guardedBy(
                    declaration.environments,
                    registration(declaration, names),
                  ),
                for (final decorator in decorators)
                  guardedBy(
                    decorator.environments,
                    decoration(decorator, names),
                  ),
              ]),
          ),
        ]),
    );
  }

  Code promise(CobaltProvidedRef entry) {
    final name = entry.name;
    return refer('scope')
        .property('promise')
        .call(
          const [],
          {if (name != null) 'name': literalString(name)},
          [typeReferenceOf(entry.type)],
        )
        .statement;
  }

  Code _hook(CobaltHookClass hook) => refer('scope').property('hookAll').call(
    [typeReferenceOf(hook.type).newInstance(const [])],
    {'debugLabel': literalString(hook.type.name)},
    [typeReferenceOf(hook.target)],
  ).statement;

  Code decoration(CobaltDecoratorClass decorator, CobaltFactoryNames names) {
    final name = decorator.name;
    final method = decorator.allNames ? 'decorateAll' : 'decorate';
    return refer('scope').property(method).call(
      [refer(names.ofDecorator(decorator)).constInstance(const [])],
      {
        if (name != null) 'name': literalString(name),
        'debugLabel': literalString(decorator.type.name),
      },
      [typeReferenceOf(decorator.target)],
    ).statement;
  }

  Code registration(
    CobaltInjectableClass declaration,
    CobaltFactoryNames names,
  ) {
    final exposed = typeReferenceOf(declaration.exposedType);
    final factory = refer(names.of(declaration)).constInstance(const []);

    final dispose = declaration.dispose;
    final named = <String, Expression>{
      if (declaration.name != null) 'name': literalString(declaration.name!),
      if (declaration.isAsyncInit && declaration.dependsOn.isNotEmpty)
        'dependsOn': literalSet({
          for (final dependency in declaration.dependsOn)
            cobaltRef('CobaltKey').constInstance([typeReferenceOf(dependency)]),
        }),
      if (dispose != null) 'dispose': functionReferenceOf(dispose),
    };

    if (declaration.takesCallSiteValues) {
      return refer('scope')
          .property(
            declaration.isAsyncInit
                ? 'registerAsyncParamFactory'
                : 'registerParamFactory',
          )
          .call([factory], named, [exposed, refer(names.argsOf(declaration))])
          .statement;
    }

    final method = declaration.isLazyAsync
        ? 'registerLazyAsyncSingleton'
        : declaration.isAsyncTransient
        ? 'registerAsyncTransient'
        : declaration.isAsyncInit
        ? 'registerAsyncSingleton'
        : switch (declaration.lifetime) {
            CobaltLifetime.transient => 'registerTransient',
            CobaltLifetime.lazySingleton => 'registerLazySingleton',
            CobaltLifetime.singleton => 'registerEagerSingleton',
          };

    return refer(
      'scope',
    ).property(method).call([factory], named, [exposed]).statement;
  }
}
