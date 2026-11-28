// GENERATED CODE - DO NOT MODIFY BY HAND

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:async' as _i687;

import 'package:cobalt/cobalt.dart' as _i573;
import 'package:cobalt_external_consumer/src/archive.dart' as _i768;
import 'package:cobalt_external_consumer/src/audit_sink.dart' as _i604;
import 'package:cobalt_external_consumer/src/audit_summary.dart' as _i431;
import 'package:cobalt_external_consumer/src/audit_trail.dart' as _i720;
import 'package:cobalt_external_consumer/src/audited_database.dart' as _i963;
import 'package:cobalt_external_consumer/src/bind_platform.dart' as _i366;
import 'package:cobalt_external_consumer/src/cache.dart' as _i108;
import 'package:cobalt_external_consumer/src/clock.dart' as _i612;
import 'package:cobalt_external_consumer/src/database.dart' as _i530;
import 'package:cobalt_external_consumer/src/device_info.dart' as _i829;
import 'package:cobalt_external_consumer/src/diagnostics.dart' as _i862;
import 'package:cobalt_external_consumer/src/document.dart' as _i601;
import 'package:cobalt_external_consumer/src/endpoint.dart' as _i416;
import 'package:cobalt_external_consumer/src/license_check.dart' as _i1023;
import 'package:cobalt_external_consumer/src/note_editor.dart' as _i59;
import 'package:cobalt_external_consumer/src/platform_module.dart' as _i455;
import 'package:cobalt_external_consumer/src/report.dart' as _i1031;
import 'package:cobalt_external_consumer/src/reporter.dart' as _i879;
import 'package:cobalt_external_consumer/src/repository.dart' as _i242;
import 'package:cobalt_external_consumer/src/search_index.dart' as _i375;
import 'package:cobalt_external_consumer/src/session_cache.dart' as _i995;
import 'package:cobalt_external_consumer/src/snapshot.dart' as _i1062;
import 'package:cobalt_external_consumer/src/system_clock.dart' as _i271;
import 'package:cobalt_external_consumer/src/telemetry.dart' as _i186;
import 'package:cobalt_external_consumer/src/traced.dart' as _i160;
import 'package:cobalt_external_consumer/src/visit.dart' as _i296;
import 'package:cobalt_external_consumer/src/visit_badge.dart' as _i112;

typedef DocumentArgs = ({int id});
typedef NoteEditorArgs = ({int id, String title, bool draft});
@Deprecated('Use DocumentArgs. Removed in 2.0.')
typedef $DocumentArgs = DocumentArgs;
@Deprecated('Use NoteEditorArgs. Removed in 2.0.')
typedef $NoteEditorArgs = NoteEditorArgs;

final class _ArchiveFactory
    implements
        _i573.CobaltAsyncFactory<_i768.Archive>,
        _i573.CobaltDescribedFactory {
  const _ArchiveFactory();

  @override
  String get implementation => 'Archive';

  @override
  _i687.Future<_i768.Archive> create(_i573.CobaltResolver resolver) async {
    final instance = _i768.Archive(resolver.get<_i530.Database>());
    await instance.init();
    return instance;
  }
}

final class _ArchiveIndexFactory
    implements
        _i573.CobaltAsyncFactory<_i768.ArchiveIndex>,
        _i573.CobaltDescribedFactory {
  const _ArchiveIndexFactory();

  @override
  String get implementation => 'ArchiveIndex';

  @override
  _i687.Future<_i768.ArchiveIndex> create(_i573.CobaltResolver resolver) async {
    final instance = _i768.ArchiveIndex(
      await resolver.getAsync<_i768.Archive>(),
    );
    await instance.init();
    return instance;
  }
}

final class _AuditSinkFactory
    implements
        _i573.CobaltAsyncFactory<_i604.AuditSink>,
        _i573.CobaltDescribedFactory {
  const _AuditSinkFactory();

  @override
  String get implementation => 'AuditSink';

  @override
  _i687.Future<_i604.AuditSink> create(_i573.CobaltResolver resolver) async {
    final instance = _i604.AuditSink();
    await instance.init();
    return instance;
  }
}

final class _AuditSummaryFactory
    implements
        _i573.CobaltAsyncFactory<_i431.AuditSummary>,
        _i573.CobaltDescribedFactory {
  const _AuditSummaryFactory();

  @override
  String get implementation => 'AuditSummary';

  @override
  _i687.Future<_i431.AuditSummary> create(_i573.CobaltResolver resolver) async {
    final instance = _i431.AuditSummary(resolver.get<_i604.AuditSink>());
    await instance.init();
    return instance;
  }
}

final class _AuditTrailFactory
    implements
        _i573.CobaltAsyncFactory<_i720.AuditTrail>,
        _i573.CobaltDescribedFactory {
  const _AuditTrailFactory();

  @override
  String get implementation => 'AuditTrail';

  @override
  _i687.Future<_i720.AuditTrail> create(_i573.CobaltResolver resolver) async {
    final instance = _i720.AuditTrail(resolver.get<_i604.AuditSink>());
    await instance.init();
    return instance;
  }
}

final class _CacheOfOrderFactory
    implements
        _i573.CobaltFactory<_i108.Cache<_i242.Order>>,
        _i573.CobaltDescribedFactory {
  const _CacheOfOrderFactory();

  @override
  String get implementation => 'Cache<Order>';

  @override
  _i108.Cache<_i242.Order> create(_i573.CobaltResolver resolver) =>
      _i108.Cache<_i242.Order>(resolver.get<_i242.Repository<_i242.Order>>());
}

final class _CacheOfUserFactory
    implements
        _i573.CobaltFactory<_i108.Cache<_i242.User>>,
        _i573.CobaltDescribedFactory {
  const _CacheOfUserFactory();

  @override
  String get implementation => 'Cache<User>';

  @override
  _i108.Cache<_i242.User> create(_i573.CobaltResolver resolver) =>
      _i108.Cache<_i242.User>(resolver.get<_i242.Repository<_i242.User>>());
}

final class _ShelfFactory
    implements _i573.CobaltFactory<_i108.Shelf>, _i573.CobaltDescribedFactory {
  const _ShelfFactory();

  @override
  String get implementation => 'Shelf';

  @override
  _i108.Shelf create(_i573.CobaltResolver resolver) =>
      _i108.Shelf(resolver.get<_i108.Cache<_i242.User>>());
}

final class _SystemClockFactory
    implements _i573.CobaltFactory<_i612.Clock>, _i573.CobaltDescribedFactory {
  const _SystemClockFactory();

  @override
  String get implementation => 'SystemClock';

  @override
  _i612.Clock create(_i573.CobaltResolver resolver) => _i271.SystemClock();
}

final class _DatabaseFactory
    implements
        _i573.CobaltAsyncFactory<_i530.Database>,
        _i573.CobaltDescribedFactory {
  const _DatabaseFactory();

  @override
  String get implementation => 'Database';

  @override
  _i687.Future<_i530.Database> create(_i573.CobaltResolver resolver) async {
    final instance = _i530.Database();
    await instance.init();
    return instance;
  }
}

final class _DiagnosticsFactory
    implements
        _i573.CobaltFactory<_i862.Diagnostics>,
        _i573.CobaltDescribedFactory {
  const _DiagnosticsFactory();

  @override
  String get implementation => 'Diagnostics';

  @override
  _i862.Diagnostics create(_i573.CobaltResolver resolver) => _i862.Diagnostics(
    resolver.get<_i829.DeviceInfo>(),
    resolver.get<_i612.Clock>(),
  );
}

final class _DocumentFactory
    implements
        _i573.CobaltAsyncParamFactory<_i601.Document, DocumentArgs>,
        _i573.CobaltDescribedFactory {
  const _DocumentFactory();

  @override
  String get implementation => 'Document';

  @override
  _i687.Future<_i601.Document> create(
    _i573.CobaltResolver resolver,
    DocumentArgs args,
  ) async {
    final instance = _i601.Document(
      resolver.get<_i530.Database>(),
      id: args.id,
    );
    await instance.init();
    return instance;
  }
}

final class _ApiEndpointApiFactory
    implements
        _i573.CobaltFactory<_i416.Endpoint>,
        _i573.CobaltDescribedFactory {
  const _ApiEndpointApiFactory();

  @override
  String get implementation => 'ApiEndpoint';

  @override
  _i416.Endpoint create(_i573.CobaltResolver resolver) => _i416.ApiEndpoint();
}

final class _CdnEndpointCdnFactory
    implements
        _i573.CobaltFactory<_i416.Endpoint>,
        _i573.CobaltDescribedFactory {
  const _CdnEndpointCdnFactory();

  @override
  String get implementation => 'CdnEndpoint';

  @override
  _i416.Endpoint create(_i573.CobaltResolver resolver) => _i416.CdnEndpoint();
}

final class _LicenseCheckFactory
    implements
        _i573.CobaltFactory<_i1023.LicenseCheck>,
        _i573.CobaltDescribedFactory {
  const _LicenseCheckFactory();

  @override
  String get implementation => 'LicenseCheck';

  @override
  _i1023.LicenseCheck create(_i573.CobaltResolver resolver) =>
      _i1023.LicenseCheck();
}

final class _NoteEditorFactory
    implements
        _i573.CobaltParamFactory<_i59.NoteEditor, NoteEditorArgs>,
        _i573.CobaltDescribedFactory {
  const _NoteEditorFactory();

  @override
  String get implementation => 'NoteEditor';

  @override
  _i59.NoteEditor create(_i573.CobaltResolver resolver, NoteEditorArgs args) =>
      _i59.NoteEditor(
        resolver.get<_i612.Clock>(),
        id: args.id,
        title: args.title,
        draft: args.draft,
      );
}

final class _PlatformModuleChannelFactory
    implements
        _i573.CobaltFactory<_i455.Channel>,
        _i573.CobaltDescribedFactory {
  const _PlatformModuleChannelFactory();

  @override
  String get implementation => 'Channel';

  @override
  _i455.Channel create(_i573.CobaltResolver resolver) =>
      const _i455.PlatformModule().channel();
}

final class _PlatformModuleEnvelopeFactory
    implements
        _i573.CobaltAsyncFactory<_i455.Envelope>,
        _i573.CobaltDescribedFactory {
  const _PlatformModuleEnvelopeFactory();

  @override
  String get implementation => 'Envelope';

  @override
  _i687.Future<_i455.Envelope> create(_i573.CobaltResolver resolver) async =>
      await const _i455.PlatformModule().envelope(
        channel: resolver.get<_i455.Channel>(),
      );
}

final class _ReportFactory
    implements
        _i573.CobaltFactory<_i1031.Report>,
        _i573.CobaltDescribedFactory {
  const _ReportFactory();

  @override
  String get implementation => 'Report';

  @override
  _i1031.Report create(_i573.CobaltResolver resolver) => _i1031.Report();
}

final class _ReporterFactory
    implements
        _i573.CobaltFactory<_i879.Reporter>,
        _i573.CobaltDescribedFactory {
  const _ReporterFactory();

  @override
  String get implementation => 'Reporter';

  @override
  _i879.Reporter create(_i573.CobaltResolver resolver) => _i879.Reporter(
    resolver.get<_i612.Clock>(),
    resolver.getOrNull<_i186.Telemetry>(),
  );
}

final class _CatalogFactory
    implements
        _i573.CobaltFactory<_i242.Catalog>,
        _i573.CobaltDescribedFactory {
  const _CatalogFactory();

  @override
  String get implementation => 'Catalog';

  @override
  _i242.Catalog create(_i573.CobaltResolver resolver) => _i242.Catalog(
    resolver.get<_i242.Repository<_i242.User>>(),
    resolver.get<_i242.Repository<_i242.Order>>(),
  );
}

final class _OrderRepositoryFactory
    implements
        _i573.CobaltFactory<_i242.Repository<_i242.Order>>,
        _i573.CobaltDescribedFactory {
  const _OrderRepositoryFactory();

  @override
  String get implementation => 'OrderRepository';

  @override
  _i242.Repository<_i242.Order> create(_i573.CobaltResolver resolver) =>
      _i242.OrderRepository();
}

final class _UserRepositoryFactory
    implements
        _i573.CobaltFactory<_i242.Repository<_i242.User>>,
        _i573.CobaltDescribedFactory {
  const _UserRepositoryFactory();

  @override
  String get implementation => 'UserRepository';

  @override
  _i242.Repository<_i242.User> create(_i573.CobaltResolver resolver) =>
      _i242.UserRepository();
}

final class _SearchIndexFactory
    implements
        _i573.CobaltAsyncFactory<_i375.SearchIndex>,
        _i573.CobaltDescribedFactory {
  const _SearchIndexFactory();

  @override
  String get implementation => 'SearchIndex';

  @override
  _i687.Future<_i375.SearchIndex> create(_i573.CobaltResolver resolver) async {
    final instance = _i375.SearchIndex(resolver.get<_i530.Database>());
    await instance.init();
    return instance;
  }
}

final class _SessionCacheFactory
    implements
        _i573.CobaltFactory<_i995.SessionCache>,
        _i573.CobaltDescribedFactory {
  const _SessionCacheFactory();

  @override
  String get implementation => 'SessionCache';

  @override
  _i995.SessionCache create(_i573.CobaltResolver resolver) =>
      _i995.SessionCache();
}

final class _SnapshotFactory
    implements
        _i573.CobaltAsyncFactory<_i1062.Snapshot>,
        _i573.CobaltDescribedFactory {
  const _SnapshotFactory();

  @override
  String get implementation => 'Snapshot';

  @override
  _i687.Future<_i1062.Snapshot> create(_i573.CobaltResolver resolver) async {
    final instance = _i1062.Snapshot(resolver.get<_i530.Database>());
    await instance.init();
    return instance;
  }
}

final class _BuiltLogFactory
    implements
        _i573.CobaltFactory<_i160.BuiltLog>,
        _i573.CobaltDescribedFactory {
  const _BuiltLogFactory();

  @override
  String get implementation => 'BuiltLog';

  @override
  _i160.BuiltLog create(_i573.CobaltResolver resolver) => _i160.BuiltLog();
}

final class _LedgerFactory
    implements _i573.CobaltFactory<_i160.Ledger>, _i573.CobaltDescribedFactory {
  const _LedgerFactory();

  @override
  String get implementation => 'Ledger';

  @override
  _i160.Ledger create(_i573.CobaltResolver resolver) => _i160.Ledger();
}

final class _ReceiptFactory
    implements
        _i573.CobaltFactory<_i160.Receipt>,
        _i573.CobaltDescribedFactory {
  const _ReceiptFactory();

  @override
  String get implementation => 'Receipt';

  @override
  _i160.Receipt create(_i573.CobaltResolver resolver) => _i160.Receipt();
}

final class _GreetingFactory
    implements
        _i573.CobaltFactory<_i296.Greeting>,
        _i573.CobaltDescribedFactory {
  const _GreetingFactory();

  @override
  String get implementation => 'Greeting';

  @override
  _i296.Greeting create(_i573.CobaltResolver resolver) =>
      _i296.Greeting(resolver.get<String>(name: 'visitor'));
}

final class _VisitBadgeFactory
    implements
        _i573.CobaltFactory<_i112.VisitBadge>,
        _i573.CobaltDescribedFactory {
  const _VisitBadgeFactory();

  @override
  String get implementation => 'VisitBadge';

  @override
  _i112.VisitBadge create(_i573.CobaltResolver resolver) =>
      _i112.VisitBadge(resolver.get<String>(name: 'visitor'));
}

final class _AuditedDatabaseDecorator
    implements _i573.CobaltDecorator<_i530.Database> {
  const _AuditedDatabaseDecorator();

  @override
  _i530.Database decorate(
    _i530.Database inner,
    _i573.CobaltResolver resolver,
  ) => _i963.AuditedDatabase(inner, resolver.get<_i720.AuditTrail>());
}

final class _TracedEndpointDecorator
    implements _i573.CobaltDecorator<_i416.Endpoint> {
  const _TracedEndpointDecorator();

  @override
  _i416.Endpoint decorate(
    _i416.Endpoint inner,
    _i573.CobaltResolver resolver,
  ) => _i416.TracedEndpoint(inner)..onInject(resolver);
}

final class _LoudGreetingDecorator
    implements _i573.CobaltDecorator<_i296.Greeting> {
  const _LoudGreetingDecorator();

  @override
  _i296.Greeting decorate(
    _i296.Greeting inner,
    _i573.CobaltResolver resolver,
  ) => _i296.LoudGreeting(inner, resolver.get<_i720.AuditTrail>());
}

final class CobaltRoot extends _i573.CobaltRootBuilder {
  const CobaltRoot({
    this.environment = _i573.CobaltEnvironment.defaultEnvironment,
  });

  final _i573.CobaltEnvironment environment;

  @override
  String get name => cobaltRootScopeName;

  @override
  bool get hasBootstrap => true;

  @override
  List<_i573.CobaltBootstrapStep> bootstrap() => cobaltBootstrapSteps;

  @override
  void build(_i573.CobaltScope scope) {
    scope.useEnvironment(environment);
    scope.promise<_i829.DeviceInfo>();
    scope.hookAll<_i160.Traced>(_i160.LogTraced(), debugLabel: 'LogTraced');
    scope.registerAsyncSingleton<_i604.AuditSink>(const _AuditSinkFactory());
    scope.registerLazySingleton<_i612.Clock>(const _SystemClockFactory());
    scope.registerEagerSingleton<_i1023.LicenseCheck>(
      const _LicenseCheckFactory(),
    );
    scope.registerLazySingleton<_i455.Channel>(
      const _PlatformModuleChannelFactory(),
      dispose: _i455.closeChannel,
    );
    scope.registerLazySingleton<_i242.Repository<_i242.Order>>(
      const _OrderRepositoryFactory(),
    );
    scope.registerLazySingleton<_i242.Repository<_i242.User>>(
      const _UserRepositoryFactory(),
    );
    scope.registerLazySingleton<_i995.SessionCache>(
      const _SessionCacheFactory(),
      dispose: _i995.closeSessionCache,
    );
    scope.registerLazySingleton<_i160.BuiltLog>(const _BuiltLogFactory());
    scope.registerLazySingleton<_i160.Ledger>(const _LedgerFactory());
    scope.registerTransient<_i160.Receipt>(const _ReceiptFactory());
    scope.registerAsyncSingleton<_i431.AuditSummary>(
      const _AuditSummaryFactory(),
      dependsOn: {const _i573.CobaltKey(_i604.AuditSink)},
    );
    scope.registerAsyncSingleton<_i720.AuditTrail>(
      const _AuditTrailFactory(),
      dependsOn: {const _i573.CobaltKey(_i604.AuditSink)},
    );
    scope.registerLazySingleton<_i108.Cache<_i242.Order>>(
      const _CacheOfOrderFactory(),
    );
    scope.registerLazySingleton<_i108.Cache<_i242.User>>(
      const _CacheOfUserFactory(),
    );
    scope.registerLazySingleton<_i862.Diagnostics>(const _DiagnosticsFactory());
    scope.registerLazySingleton<_i416.Endpoint>(
      const _ApiEndpointApiFactory(),
      name: 'api',
    );
    scope.registerLazySingleton<_i416.Endpoint>(
      const _CdnEndpointCdnFactory(),
      name: 'cdn',
    );
    scope.registerParamFactory<_i59.NoteEditor, NoteEditorArgs>(
      const _NoteEditorFactory(),
    );
    scope.registerAsyncSingleton<_i455.Envelope>(
      const _PlatformModuleEnvelopeFactory(),
    );
    scope.registerLazySingleton<_i879.Reporter>(const _ReporterFactory());
    scope.registerLazySingleton<_i242.Catalog>(const _CatalogFactory());
    scope.registerLazySingleton<_i108.Shelf>(const _ShelfFactory());
    scope.registerAsyncSingleton<_i530.Database>(const _DatabaseFactory());
    scope.registerLazyAsyncSingleton<_i768.Archive>(const _ArchiveFactory());
    scope.registerAsyncParamFactory<_i601.Document, DocumentArgs>(
      const _DocumentFactory(),
    );
    scope.registerAsyncSingleton<_i375.SearchIndex>(
      const _SearchIndexFactory(),
      dependsOn: {
        const _i573.CobaltKey(_i530.Database),
        const _i573.CobaltKey(_i720.AuditTrail),
      },
    );
    scope.registerAsyncTransient<_i1062.Snapshot>(const _SnapshotFactory());
    scope.registerLazyAsyncSingleton<_i768.ArchiveIndex>(
      const _ArchiveIndexFactory(),
    );
    scope.registerTransient<_i1031.Report>(const _ReportFactory());
    scope.decorate<_i530.Database>(
      const _AuditedDatabaseDecorator(),
      debugLabel: 'AuditedDatabase',
    );
    scope.decorateAll<_i416.Endpoint>(
      const _TracedEndpointDecorator(),
      debugLabel: 'TracedEndpoint',
    );
  }
}

@Deprecated('Use CobaltRoot. Removed in 2.0.')
typedef $CobaltRootScope = CobaltRoot;

final class VisitScope extends _i573.CobaltChildScopeBuilder {
  const VisitScope(this.visitor, {this.environment});

  final String visitor;

  final _i573.CobaltEnvironment? environment;

  @override
  Type get marker => _i296.Visit;

  @override
  List<Object?> get markerValues => [visitor, environment];

  @override
  void build(_i573.CobaltScope scope) {
    final environment =
        this.environment ??
        scope.environment ??
        _i573.CobaltEnvironment.defaultEnvironment;
    scope.useEnvironment(environment);
    scope.registerSingleton<String>(visitor, name: 'visitor');
    scope.registerLazySingleton<_i296.Greeting>(const _GreetingFactory());
    if (environment.matches(const <String>{'prod'})) {
      scope.registerLazySingleton<_i112.VisitBadge>(const _VisitBadgeFactory());
    }
    scope.decorate<_i296.Greeting>(
      const _LoudGreetingDecorator(),
      debugLabel: 'LoudGreeting',
    );
  }
}

List<_i573.CobaltBootstrapStep> get cobaltBootstrapSteps => [
  _i366.BindPlatform(),
];
@Deprecated('Use cobaltBootstrapSteps. Removed in 2.0.')
List<_i573.CobaltBootstrapStep> get $cobaltBootstrap => cobaltBootstrapSteps;
const String cobaltRootScopeName = 'consumer';
@Deprecated('Use cobaltRootScopeName. Removed in 2.0.')
const String $cobaltRootScopeName = cobaltRootScopeName;
_i687.Future<_i573.CobaltScope> startCobalt({
  _i573.CobaltEnvironment environment =
      _i573.CobaltEnvironment.defaultEnvironment,
  List<_i573.CobaltOverride<Object>> overrides = const [],
  Duration? initTimeout,
}) => _i573.CobaltApplication.start(
  root: CobaltRoot(environment: environment),
  bootstrap: cobaltBootstrapSteps,
  rootName: cobaltRootScopeName,
  overrides: overrides,
  initTimeout: initTimeout,
);
@Deprecated('Use startCobalt. Removed in 2.0.')
_i687.Future<_i573.CobaltScope> $startCobalt({
  _i573.CobaltEnvironment environment =
      _i573.CobaltEnvironment.defaultEnvironment,
  List<_i573.CobaltOverride<Object>> overrides = const [],
  Duration? initTimeout,
}) => startCobalt(
  environment: environment,
  overrides: overrides,
  initTimeout: initTimeout,
);
