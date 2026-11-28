<p align="center">
  <a href="GUIDE_MANUAL.md">English</a> · <a href="GUIDE_MANUAL.ru.md">Русский</a> · <a href="GUIDE_MANUAL.zh-CN.md">中文</a> · <a href="GUIDE_MANUAL.ko.md">한국어</a>
</p>

> Перевод [GUIDE_MANUAL.md](GUIDE_MANUAL.md). Канонический текст — английский: при расхождении верен он.

# Manual Mode

Cobalt без кодогенерации: ни аннотаций, ни `build_runner`, ничего не генерируется и нечего коммитить.
Регистрации пишете вы, а рантайм — тот же самый, под который пишет генератор.

Это фреймворк целиком, а не его урезанная версия. Всё, что эмитит генератор, выражено в терминах
того, что описано в этом документе, — таков стоящий инвариант проекта: в тот момент, когда генерации
понадобится что-то, чего не выражает Manual Mode, это два фреймворка под одним именем.

Берите этот режим, когда постепенно мигрируете существующий контейнер, когда граф достаточно мал,
чтобы шаг сборки не окупался, или когда вы в пакете, куда шаг сборки не добавить вовсе. Когда
захочется, чтобы граф проверялся на сборке, а не в рантайме, — читайте
[GUIDE_CODEGEN.ru.md](GUIDE_CODEGEN.ru.md): оба режима композируются в одном графе, так что это не
решение, в котором вы застреваете.

**Слова, которые использует этот гайд.**

- **Скоуп**: набор регистраций со своим временем жизни, например приложение, сессия пользователя или
  экран. Скоупы образуют дерево, дочерний читает через родителей, а разбор скоупа закрывает все, что в
  нем построено.
- **Регистрация**: то, что скоуп знает о типе: как его построить и сколько живет результат.
- **Резолв**: запрос экземпляра у скоупа через `get`, `getAsync` или `context.cobalt`.
- **Время жизни**: сколько живет экземпляр. Синглтон строится один раз и принадлежит скоупу;
  transient строится заново на каждый резолв и принадлежит тому, кто его запросил.
- **Lazy**: строится при первом резолве, а не при старте скоупа.
- **Override**: замена регистрации, которая ставится при создании скоупа, в основном в тестах.
- **Bootstrap**: работа, которая обязана закончиться до построения графа, например загрузка конфига.

---

## Содержание

**Для первого приложения хватит разделов 1–5:** установка, регистрация, запуск приложения, чтение в
виджете. Остальное — когда понадобится: каждый раздел отвечает на один вопрос. Самое маленькое целое
приложение, с генератором, — [`examples/hello`](examples/hello).

**Дальше по порядку:** свой скоуп (запись «Сессионный скоуп» в галерее и
[раздел 6](#6-скоупы-которые-кончаются-раньше-приложения)), затем тест с подменой зависимости
([`examples/testing_patterns`](examples/testing_patterns) и [раздел 13](#13-тесты)). Без Flutter:
[`examples/manual_mode`](examples/manual_mode) и [`examples/teardown`](examples/teardown), оба на
чистом Dart.

1. [Установка](#1-установка)
2. [Первый граф](#2-первый-граф)
3. [Регистрация и чтение](#3-регистрация-и-чтение)
4. [Запуск Flutter-приложения](#4-запуск-flutter-приложения)
5. [Чтение из графа в виджете](#5-чтение-из-графа-в-виджете)
6. [Скоупы, которые кончаются раньше приложения](#6-скоупы-которые-кончаются-раньше-приложения)
7. [Как закрывается то, что вы зарегистрировали](#7-как-закрывается-то-что-вы-зарегистрировали)
8. [Работа, которая обязана завершиться до старта](#8-работа-которая-обязана-завершиться-до-старта)
9. [Значения, приходящие с места вызова](#9-значения-приходящие-с-места-вызова)
10. [Опциональные зависимости](#10-опциональные-зависимости)
11. [Один граф, несколько сборок](#11-один-граф-несколько-сборок)
12. [Наблюдение за графом](#12-наблюдение-за-графом)
13. [Тесты](#13-тесты)
14. [Ошибки, о которых стоит знать заранее](#14-ошибки-о-которых-стоит-знать-заранее)
15. [Когда добавлять генератор](#15-когда-добавлять-генератор)

---

## 1. Установка

Для программы на чистом Dart — CLI, сервера, пакета без виджетов — одна зависимость:

```yaml
environment:
  sdk: ^3.10.0

dependencies:
  cobalt: ^1.0.0
```

Flutter-приложение добавляет биндинги, которые реэкспортируют весь рантайм, поэтому оба сразу
импортировать не нужно:

```yaml
environment:
  sdk: ^3.10.0
  flutter: ">=3.38.0"

dependencies:
  cobalt: ^1.0.0
  cobalt_flutter: ^1.0.0

dev_dependencies:
  cobalt_test: ^1.0.0
  cobalt_test_flutter: ^1.0.0
```

**Отсюда никуда не упираешься.** Пол — Dart `^3.10.0` / Flutter `>=3.38.0`, тот же самый, что
просит [GUIDE_CODEGEN.ru.md](GUIDE_CODEGEN.ru.md), поэтому добавить генератор позже — это выбор, а
не апгрейд; как эти два режима складываются, см. [§15](#15-когда-добавлять-генератор).

Опционально и только если нужно: `cobalt_go_router` — скоуп на навигационный флоу, `cobalt_bloc` —
чтобы скоуп умел закрывать блок, `cobalt_inspector` — смотреть на граф в работающем приложении, и
один из `cobalt_talker` / `cobalt_logging` / `cobalt_logger` для наблюдаемости.

Ничему здесь не нужны `cobalt_generator`, `build_runner` и `cobalt_lint` — они принадлежат другому
режиму.

---

## 2. Первый граф

Три части: классы, фабрика на класс и билдер, который их регистрирует.

```dart
import 'package:cobalt/cobalt.dart';

class Clock {
  DateTime now() => DateTime.now();
}

class EventLog implements Disposable {
  final entries = <String>[];

  void add(String entry) => entries.add(entry);

  @override
  void dispose() => entries.clear();
}
```

**Фабрика** — это объект, а не замыкание. Именно поэтому она может быть `const`, не носить
захваченного состояния и переиспользоваться между всеми запусками графа; замыкание захватило бы то,
что оказалось в области видимости в месте, где вы его написали, — а это и есть тот баг, из-за
которого второй старт переиспользует объекты первого.

```dart
class ClockFactory implements CobaltFactory<Clock> {
  const ClockFactory();

  @override
  Clock create(CobaltResolver resolver) => Clock();
}

class EventLogFactory implements CobaltFactory<EventLog> {
  const EventLogFactory();

  @override
  EventLog create(CobaltResolver resolver) => EventLog();
}
```

Зависимости резолвятся внутри `create`, из переданного резолвера:

```dart
class ReportFactory implements CobaltFactory<Report> {
  const ReportFactory();

  @override
  Report create(CobaltResolver resolver) =>
      Report(resolver.get<Clock>(), resolver.get<EventLog>());
}
```

**Билдер скоупа** говорит, что в скоупе лежит. Он только регистрирует и никогда не резолвит: резолв
во время `build` читал бы граф, который ещё описывается.

```dart
class AppScope implements CobaltScopeBuilder {
  const AppScope();

  @override
  void build(CobaltScope scope) {
    scope
      ..registerLazySingleton<Clock>(const ClockFactory())
      ..registerLazySingleton<EventLog>(const EventLogFactory())
      ..registerLazySingleton<Report>(const ReportFactory());
  }
}

Future<void> main() async {
  final app = await CobaltApplication.start(root: const AppScope(), rootName: 'app');

  app.get<EventLog>().add('started at ${app.get<Clock>().now()}');

  await app.dispose();
}
```

Порядок регистраций значения не имеет. `Report` можно зарегистрировать раньше `Clock`: во время
`build` ничего не строится, а к моменту первого резолва существуют все регистрации.

Глобального контейнера нет. `CobaltApplication.start` отдаёт вам корень, ничего не лежит в окружении,
поэтому два графа в одном процессе не связаны, а тесты идут параллельно.

`examples/manual_mode` — это оно же, целиком и запускаемое:

```bash
cd examples/manual_mode && dart run
```

---

## 3. Регистрация и чтение

### Девять способов зарегистрировать

| Вызов | Когда строится | Скоуп удерживает |
|---|---|---|
| `registerSingleton<T>(value)` | уже построено вами | да |
| `registerEagerSingleton<T>(factory)` | сразу, самим скоупом | да |
| `registerLazySingleton<T>(factory)` | при первом резолве | да |
| `registerAsyncSingleton<T>(factory)` | в `init()`, в порядке зависимостей | да |
| `registerLazyAsyncSingleton<T>(factory)` | при первом `getAsync` | да |
| `registerTransient<T>(factory)` | на каждый резолв | нет |
| `registerAsyncTransient<T>(factory)` | на каждый `getAsync` | нет |
| `registerParamFactory<T, P>(factory)` | на каждый резолв, из аргумента | нет |
| `registerAsyncParamFactory<T, P>(factory)` | на каждый `getAsyncWithParam`, из аргумента | нет |

«Удерживает» — и есть всё различие, и оно решает разбор: скоуп освобождает удержанное, а транзиент
освобождать некому — см. [§7](#7-как-закрывается-то-что-вы-зарегистрировали).

До 1.10 `registerTransient` и `registerAsyncTransient` назывались `registerFactory` и
`registerAsyncFactory`. Старые имена по-прежнему работают, но помечены устаревшими и уйдут в 2.0;
`dart fix --apply` переименует их.

Квалификатор `name` делает вторую регистрацию того же типа законной, потому что ключ — это тип
**и** имя:

```dart
scope
  ..registerLazySingleton<Logger>(const AppLoggerFactory())
  ..registerLazySingleton<Logger>(const AuditLoggerFactory(), name: 'audit');
```

Один и тот же ключ дважды в одном скоупе — исключение. Заменить регистрацию без него можно двумя
способами: override, отданный скоупу-владельцу ключа, и регистрация в дочернем скоупе, которая
затеняет её для того, что резолвится ниже, — см. [§13](#13-тесты).

### Шесть способов прочитать

```dart
scope.get<Repository>();                       // бросает, если ничего не зарегистрировано
scope.getOrNull<Telemetry>();                  // вместо этого null — см. §10
scope.get<Logger>(name: 'audit');              // именованная регистрация
scope.getAll<NoteFormatter>();                 // все регистрации типа, ближний скоуп первым
scope.getWithParam<Counter, String>('alice');  // параметризованная
await scope.getAsync<SearchEngine>();          // сначала строит ленивую async — см. §8
```

`isRegistered<T>()` отвечает, ничего не строя.

Резолв идёт вверх: этот скоуп, затем родитель, и так до корня. `getAll` собирает по всей цепочке,
ближние первыми, и затенённый ключ берёт ровно один раз — из ближайшего скоупа, где он есть.

### Как посмотреть, что в скоупе лежит

Диагностика, и ничего из этого ничего не строит:

```dart
scope.keys;                  // свои регистрации, в порядке регистрации
scope.visibleKeys;           // они же плюс унаследованные, с указанием скоупа-владельца
scope.root;                  // вершина дерева
scope.describeTree();        // дерево текстом

final info = scope.registrationOf(const CobaltKey(SearchEngine));
info?.kind;                  // lazyAsyncSingleton, transient и так далее
info?.implementation;        // класс, который она строит, если фабрика его называет
info?.decorators;            // что ее оборачивает, от внутреннего к внешнему
info?.isOverridden;          // пришла ли она из подмены
```

`visibleKeys` — карта, а не множество, по причине, которую стоит усвоить сразу: фабрика выполняется
на скоупе, которому принадлежит **её собственная** регистрация, а не на том, у которого вы спросили.
Знание владельца ключа и говорит, будет ли подмена видна, — см. [§13](#13-тесты).

`registrationOf`, как и `get`, отвечает и за предков, а если ключ никто не регистрирует, возвращает
null. `hooks` и `adoptedTypes` перечисляют хуки, добавленные в скоуп, и то, что отдано в `adopt`, а
`CobaltScope.previewRegistrations(builder)` показывает, что регистрирует билдер, ничего не строя.
`describeTree()` нужен для чтения, а не для разбора: вид его текста может измениться в любом релизе.

Они заменяют read-only члены `debug…` (`debugDescribeTree`, `debugKindOf`, `debugDecoratorsOf` и
остальные): те по-прежнему работают, но помечены устаревшими и уйдут в 2.0.

Чтобы разрешить зависимость по ключу, а не по типу, — это нужно инструменту, который обходит `keys`:
Dart не умеет превратить `Type` обратно в аргумент типа, — есть `resolveKey`, `resolveKeyAsync` и
`resolveKeyWithParamAsync`:

```dart
final engine = await scope.resolveKeyAsync(const CobaltKey(SearchEngine));
```

Они бросают то же, что `get`, `getAsync` и `getAsyncWithParam`, возвращают null для ключа, который
никто не регистрирует, и входят в стабильный API. Они заменяют `@experimental`-члены
`debugResolve…`, устаревшие с 1.10 и удаляемые в 2.0; `dart fix --apply` переименует их, кроме
`debugResolveWithParam`: его замена возвращает `Future`.

---

### Обёртка вокруг регистрации

Декоратор оборачивает то, что отдаёт регистрация, не трогая её класс, — логирование, повторы, кэш,
метрика вокруг чужого клиента:

```dart
class LoggingApi implements CobaltDecorator<ApiClient> {
  const LoggingApi();

  @override
  ApiClient decorate(ApiClient inner, CobaltResolver resolver) =>
      LoggedApiClient(inner, resolver.get<Logger>());
}

scope
  ..registerLazySingleton<ApiClient>(const ApiClientFactory())
  ..decorate<ApiClient>(const LoggingApi());
```

Декораторы применяются в порядке добавления, первый — самый внутренний, и видят резолвер скоупа,
которому принадлежит регистрация. Удерживаемая регистрация декорируется один раз, при первом резолве,
и результат общий для всех; transient и параметризованная — при каждой сборке. Где `decorate` стоит
относительно регистрации внутри `build()`, неважно, а override декорируется так же, как регистрация,
которую он заменил.

Скоуп по-прежнему владеет внутренним экземпляром и закрывает его один раз; декоратору закрывать
нечего. Отвергаются три ошибки: декорирование ключа, который уже резолвили (его держатели остались бы
с необёрнутым экземпляром), декорирование ключа, которого скоуп не регистрирует, — `runBuilder`
называет предка-владельца, — и декоратор, резолвящий собственный ключ, — это `CobaltCycleError`.

Чтобы обернуть все регистрации типа — безымянный `ApiClient` и каждый именованный, — используйте
`decorateAll`:

```dart
scope.decorateAll<ApiClient>(const LoggingApi());
```

Он оборачивает регистрации типа, добавленные и до него, и после, и делит один порядок с `decorate`:
всё, что оборачивает ключ, применяется в порядке добавления, неважно, добавлено оно для ключа или для
его типа. Отвергается он в тех же двух случаях: ключ этого типа уже резолвили или скоуп не
регистрирует ни одного ключа этого типа.


Декоратор обязан вернуть то, что обещала его регистрация, поэтому «всё, что является `Loggable`», ему
недоступно: обёртка над `Loggable` — это не тот `Api`, который регистрация `Api` обещала вызывающим.
Для этого есть хук. Он видит каждый экземпляр своего типа, который строит скоуп — или любой скоуп
ниже, — какой бы регистрацией он ни был построен, и передаёт его дальше без изменений:

```dart
final class JoinRegistry extends CobaltHook<Loggable> {
  const JoinRegistry();

  @override
  void onBuilt(Loggable instance, CobaltResolver resolver) =>
      resolver.get<LogRegistry>().add(instance);
}

scope.hookAll<Loggable>(const JoinRegistry());
```

Он срабатывает, когда экземпляр построен и взят скоупом, до того как его кто-то получит, на том, что
сделала фабрика, — до обёрток декораторов, — и для любого вида регистрации, включая eager и
асинхронные; значение, переданное через `registerSingleton`, построено не здесь и через хук не
проходит. Хуки предка срабатывают раньше хуков самого скоупа, внутри скоупа — в порядке добавления, а
`resolver` — это скоуп, который построил экземпляр. Хук, бросивший исключение, роняет вызов, который
запросил экземпляр, как это делает `@injected`-поле. Хук, добавленный после того, как скоуп или скоуп
ниже что-то построил, отвергается с `CobaltHookError` — он бы это пропустил, — так что добавляйте хуки
там, где собирается скоуп, раньше любых eager-регистраций.

Хук — базовый класс с двумя методами, оба пустые, пока их не переопределили. Второй, `onReleased`,
отменяет первый: когда скоуп закрывается, каждый удерживаемый им экземпляр возвращается через хуки,
через которые прошёл, — от внутреннего к внешнему и до того, как его закроют, — чтобы то, что попало в
реестр, могло из него выйти, пока ещё работает. Transient не возвращается никогда: он принадлежал
вызывающему, а не скоупу.

## 4. Запуск Flutter-приложения

Корнем владеет `CobaltAppScope`: строит граф, публикует его в дерево, разбирает при размонтировании и
превращает упавший старт в экран с повтором вместо приложения, которое умерло до первого кадра.

Ставьте его в `MaterialApp.builder`, а не над `MaterialApp`. Там он оказывается ниже `Theme`,
`Directionality` и `Localizations`, поэтому `loading` и `errorBuilder` — обычные экраны, а не второй
`MaterialApp`:

```dart
void main() => runApp(
  MaterialApp(
    theme: appTheme,
    builder: CobaltAppScope.builder(
      root: const AppScope(),
      bootstrap: () => [const BindPlatform()],
      rootName: 'app',
      loading: const Scaffold(body: Center(child: CircularProgressIndicator())),
      errorBuilder: (context, error, retry) => StartupFailed(error: error, retry: retry),
    ),
    home: const HomeScreen(),
  ),
);
```

`bootstrap` — функция, а не список, и это принципиально: шаги держат ресурсы, и рестарт обязан
получить новые. Хранимый список молча отдал бы второму старту те же объекты.

`CobaltAppScope.of(context).restart()` пересобирает граф — тот же вызов повторяет упавший старт.

Если у приложения уже есть свой `builder`, композируйте сами, а не ждите, что фреймворк сольёт два:

```dart
builder: (context, child) => CobaltAppScope(
  root: const AppScope(),
  child: myWrapper(child!),
),
```

---

**Порядок внутри `build()` значим для жадных регистраций и безразличен для ленивых.**
`registerLazySingleton` — это обещание построить позже, поэтому ему всё равно, что зарегистрировано
выше или ниже. `registerSingleton` строит **сейчас**, и всё, что он резолвит, должно быть
зарегистрировано уже. Всплывает это при композиции рукописного билдера поверх сгенерированного:
ставьте жадные после контейнера или делайте их ленивыми.

**Hot reload, изменивший граф, перезапускает его.** Reload подменяет код, но не запускает `build()`
заново, поэтому только что добавленная регистрация иначе ждала бы hot restart. На каждом reload
`CobaltAppScope` ещё раз прогоняет `root`, ничего не строя, сравнивает регистрации с живым корнем и —
только если ключ добавлен, удалён, сменил время жизни или, у сгенерированной фабрики, реализацию —
вызывает `restart()`, печатая, что изменилось. Reload, затронувший виджеты или тело фабрики,
оставляет граф и состояние экранов как есть. `restartOnGraphChange: false` это выключает; у
`CobaltAppScope.start` нет билдера для сравнения, а список `bootstrap` не сравнивается.

## 5. Чтение из графа в виджете

```dart
final repository = context.cobalt<Repository>();
final formatters = context.cobaltAll<NoteFormatter>();
final counter = context.cobaltWithParam<Counter, String>('alice');
final scope = context.cobaltScope;
```

Каждый резолвит из **ближайшего** скоупа над виджетом и дальше идёт вверх, поэтому регистрация во
флоу или сессионном скоупе затеняет корневую для всего, что внутри.

Об одном стоит знать до того, как оно случится: `Navigator.push` строит новый маршрут из контекста
навигатора, а не из виджета, который его толкнул. Экран, прекрасно резолвящий на своём месте,
бросит `CobaltNoScopeError`, если тот же виджет открыть пушем, а провайдер, из которого он читал,
живёт **внутри** толкающего экрана. Передавайте скоуп явно или пушьте ниже провайдера.

---

## 6. Скоупы, которые кончаются раньше приложения

Ради этого фреймворк и написан. Скоуп — узел дерева, он владеет тем, что построил, и его разбор
уносит с собой всё, что ниже.

### Сессия

```dart
class SessionScope implements CobaltScopeBuilder {
  const SessionScope();

  @override
  void build(CobaltScope scope) => scope
    ..registerLazySingleton<Draft>(const DraftFactory())
    ..registerLazySingleton<SyncQueue>(const SyncQueueFactory());
}

class SessionManager {
  SessionManager(CobaltScope root) : _session = CobaltScopeHolder(root);

  final CobaltScopeHolder _session;

  CobaltScope? get scope => _session.current;

  Future<void> signIn(User user) =>
      _session.open('session:${user.id}', const SessionScope());

  Future<void> signOut() => _session.close();
}
```

`CobaltScopeHolder` держит одну сессию за раз: `open` закрывает предыдущую, а каждый `open` и
`close` выполняется после вызванных раньше. Поэтому выход, пришедший, пока вход еще запускается,
закроет эту сессию, а не промахнется и не оставит ее открытой.

Логаут — это `await scope.dispose()`. Ни один репозиторий не подписывается на сессионный стрим, и ни
один доменный интерфейс не обрастает методом `reset()`, которого он не хотел.

`open` создает дочерний скоуп, выполняет над ним builder и ждет `init()`, который строит его
async-регистрации. Если builder или `init()` бросает исключение, дочерний скоуп закрывается до того,
как ошибка дойдет до вас, так что неудачный вход ничего после себя не оставляет. Те же три шага вручную:
`push`, `runBuilder` и `init()`, когда между ними нужно что-то сделать.

### Экран

```dart
CobaltScopeWidget(
  name: 'editor',
  builder: const EditorScope(),
  child: const EditorBody(),
)
```

Создаётся при монтировании, разбирается при размонтировании. Учтите: скоуп публикуется только после
`init()`, поэтому даже полностью синхронный граф даёт один кадр `loading`.

### Навигационный флоу

С `cobalt_go_router` время жизни задаёт флоу, а не виджет, который вы не забыли поставить:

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

class OrderFlowScope implements CobaltScopeBuilder {
  const OrderFlowScope(this.orderId);

  final String orderId;

  @override
  void build(CobaltScope scope) =>
      scope.registerLazySingleton<OrderDraft>(OrderDraftFactory(orderId));
}
```

Обратите внимание: `OrderDraftFactory` здесь не `const` — она несёт id заказа. Фабрика, принимающая
конфигурацию, — это нормально; чего ей нельзя, так это захватывать окружающий граф.

Навигация между `summary` и `payment` сохраняет один скоуп. Выход из флоу его разбирает. `identity`
отвечает на единственный вопрос, который роутер решить не может: одно ли это флоу — `/orders/1` и
`/orders/2`.

Таблицу роутов стройте **один раз**, вместе с роутером. Новый экземпляр `CobaltShellRoute` — это
другой флоу с точки зрения go_router, поэтому пересборка списка на каждом кадре разбирала бы скоуп
на каждом кадре.

Вкладки устроены так же — `CobaltStatefulShellRoute` и `CobaltStatefulShellBranch`, — с одной
особенностью, которую стоит назвать прямо: ветка держится **живой**, а не **видимой**. go_router
сохраняет навигаторы веток за экраном, поэтому скоуп вкладки живёт до закрытия шелла, а не до
переключения с неё.

---

## 7. Как закрывается то, что вы зарегистрировали

Скоуп освобождает удержанное в обратном порядке **создания**, а не объявления. Именно это различие —
баг рукописных контейнеров: компонент, объявленный первым, но созданный последним, умирает первым,
пока от него ещё кто-то зависит.

В Dart нет структурной типизации, поэтому совпадающего метода `dispose()` самого по себе
недостаточно. Скажите, какой это интерфейс:

```dart
class Cache implements Disposable {
  @override
  void dispose() { ... }
}

class Database implements AsyncDisposable {
  @override
  Future<void> dispose() async { ... }
}
```

Для типа, который вам не изменить — из SDK, из чужого пакета, за базовым классом, — назовите
teardown прямо в регистрации:

```dart
scope.registerLazySingleton<http.Client>(
  const ClientFactory(),
  dispose: (client) => client.close(),
);

scope.registerAsyncSingleton<Isar>(
  const IsarFactory(),
  dispose: (isar) => isar.close(),
);
```

`dispose:` есть только у регистраций, которые скоуп удерживает. У `registerTransient` и
`registerParamFactory` его нет: транзиент закрывать не скоупу — случай сделан невыразимым по
построению, а не проверяемым в рантайме. Если транзиент чем-то владеет, то владеет им и его
потребитель.

### Flutter-типы, которые выглядят закрываемыми и не являются

`ChangeNotifier.dispose` совпадает с `Disposable.dispose` дословно — и всё равно скоупу невидим,
потому что Dart сопоставляет интерфейсы по имени, а не по форме. Скажите об этом:

```dart
class Filters extends ChangeNotifier implements Disposable {}
```

Для блоков `cobalt_bloc` — это одна строка:

```dart
class CounterCubit extends Cubit<int> with CobaltBloc {
  CounterCubit() : super(0);
}
```

или, где миксин не достанет, `dispose: closeBloc` в регистрации.

Дальше отдавайте блок в дерево виджетов через `BlocProvider.value` и никогда через
`BlocProvider(create:)`: второй закрывает то, что ему передали, при размонтировании, тогда как скоуп
всё ещё держит объект и на следующем резолве отдаст мёртвый.

### Когда разбор идёт не так

Он best-effort по замыслу. Упавший шаг записывается, остальные всё равно выполняются; у всего дерева
один дедлайн; скоуп всегда доходит до `disposed`. Несделанное перечисляется в `CobaltDisposeError` —
`failures`, `timeouts`, `hasTimeout` — вместо того, чтобы первая ошибка спрятала остальные девять.

Второй `dispose()`, как и родитель, закрывающий уже закрывающийся дочерний скоуп, ждёт идущий разбор
и завершается без ошибки: `CobaltDisposeError` получает только вызов, который его начал, и действует
только его `timeout`, а родитель всё равно перестаёт ждать по своему дедлайну. Вызов изнутри самого
разбора, из `AsyncDisposable.dispose` или наблюдателя, возвращается сразу и не ждёт сам себя. Так же
возвращается вызов из сборки, которую разбор ждёт: async-синглтона `init()` или ленивого
async-синглтона того же скоупа. Закрытие предка изнутри такой сборки не покрыто: предок ждёт этот
скоуп, тот ждёт сборку, и так до дедлайна этого скоупа.

`adopt` привязывает к жизни скоупа объект, не являющийся зависимостью, — подписку или таймер,
который никто не резолвит:

```dart
scope.adopt(subscription, dispose: (it) => it.cancel());
```

`examples/teardown` прогоняет все это в консольной программе и печатает каждый шаг: обратный порядок
создания, `adopt`, упавший и зависший сервис под общим дедлайном и `CobaltDisposeError`, которым это
заканчивается:

```bash
cd examples/teardown && dart run bin/main.dart
```

---

## 8. Работа, которая обязана завершиться до старта

Две фазы, отвечают на разные вопросы.

**Фаза 0 — bootstrap-шаги.** До того, как контейнер существует: платформенные биндинги, удалённый
конфиг, всё, что нужно самому графу. Шаги идут строго в том порядке, в каком перечислены, и не могут
ничего инъектировать — инъектировать пока неоткуда.

```dart
class BindPlatform implements CobaltBootstrapStep {
  const BindPlatform();

  @override
  String get name => 'bind-platform';

  @override
  Future<void> run() async => WidgetsFlutterBinding.ensureInitialized();
}

final app = await CobaltApplication.start(
  root: const AppScope(),
  bootstrap: const [BindPlatform(), LoadRemoteConfig()],
  rootName: 'app',
);
```

Отработав, шаги усыновляются корневым скоупом: шаг, который что-то открыл, закрывается вместе с ним
— последним, после всего, что построено поверх. Если шаг падает, уже отработавшие освобождаются в
обратном порядке до того, как ошибка будет переброшена: скоупа, которому их можно передать, ещё нет.

**Фаза 1 — асинхронные синглтоны.** Внутри контейнера, в порядке зависимостей:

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

`dependsOn` — ребро порядка, а не инъекция: `Database` вы всё равно резолвите внутри
`SearchIndexFactory.create`. Независимые инициализаторы одного уровня едут вместе через
`Future.wait`; ждёт только тот, кто действительно зависит. Цикл бросает `CobaltCycleError` с путём, а
не подвисает.

Указание ключа, который зарегистрирован, но **не** async, — ошибка, а не no-op: ждать нечего.
Указание того, что async в **предке**, разрешено и игнорируется: предок отработал свою фазу 1 ещё до
того, как этот скоуп появился.

`CobaltApplication.start` возвращается, когда обе фазы закончены, поэтому нет ни `allReady()`, ни
состояния «зарегистрировано, но не готово».

Async-регистрации обязаны существовать до `init()`. Он берёт те, что находит на старте, и
отрабатывает один раз, поэтому регистрация ещё одной в уже активный скоуп — ошибка, а не что-то, что
молча никогда не построится. Поднимите дочерний скоуп и инициализируйте его.

Инициализатор, который ждёт сокета, так и не ответившего, навсегда держит приложение на заставке. Дайте
фазе 1 бюджет — и она вместо этого упадёт, назвав, чего ждала:

```dart
final app = await CobaltApplication.start(
  root: const AppScope(),
  initTimeout: const Duration(seconds: 15),
);
```

По его истечении `init` бросает `CobaltInitTimeoutError` со списком async-синглтонов, которые ещё не
построены, а корень закрывается, как любой другой, не сумевший стартовать. Future нельзя отменить,
поэтому сборки в полёте доходят до конца — каждая закрывается, как только завершится, и следующий
уровень не начинается. `scope.init(timeout:)` делает то же для скоупа, который вы инициализируете
сами, а `CobaltAppScope(initTimeout:)` превращает это в экран `errorBuilder`. Без таймаута init ждёт
сколько потребуется, как и раньше.

`init()`, который бросил ошибку, упал ли инициализатор, истёк ли таймаут или `dependsOn` нельзя
дождаться, оставляет скоуп в состоянии `failed`. Его по-прежнему можно закрыть: построенное
разрешается, недостроенный async-синглтон бросает `CobaltNotReadyError`, повторный `init()`
возвращает ту же ошибку, а новая регистрация async-синглтона (`registerAsyncSingleton`) бросает.
`CobaltApplication.start` и `open` закрывают такой скоуп сами; тот, что вы инициализируете сами,
закрываете вы.

Всё, что бросает Cobalt, это `CobaltError`, наследник `StateError`: чаще всего это ошибка в графе,
её исправляют, а не обрабатывают. Четыре сбоя приходят из среды и вдобавок реализуют `Exception`:
`CobaltBootstrapError`, `CobaltInitTimeoutError`, `CobaltWarmUpError` и `CobaltDisposeError`. С
1.10.0 `on CobaltError` ловит и `CobaltCycleError`, а `on Exception` ловит эти четыре; в `catch`,
где `on CobaltError` стоит перед `on CobaltCycleError` или `on Exception` перед одним из четырёх,
вторая ветка не выполняется никогда.

### Построить, когда впервые попросят

Фаза 1 строит всё на старте. Для дорогого объекта, который живёт всё приложение, но нужен немногим
экранам, это неудачный размен — зарегистрируйте его лениво, и ничего не построится до первого
`getAsync`:

```dart
scope.registerLazyAsyncSingleton<SearchEngine>(const SearchEngineFactory());

final engine = await scope.getAsync<SearchEngine>();
```

Скоуп удерживает и освобождает его как любой другой синглтон — в порядке **создания**.
Одновременные вызовы делят одну сборку. Упавшая сборка не запоминается: ошибку получает каждый, кто
ждал, а следующий вызов пробует заново. Регистрировать такой объект можно и после `init()` — фазы,
которую можно пропустить, у него нет.

Синхронное чтение работает, когда объект уже построен. До того `get` бросает `CobaltLazyAsyncError`
с подсказкой про `getAsync` — как и `getAll`, у которого рядом есть `getAllAsync`. Ленивая фабрика
может ждать другую ленивую регистрацию через свой резолвер; цепочка, вернувшаяся к собственному
ключу, — это `CobaltCycleError` с путём, а не зависание. Async-синглтон не может назвать ленивый в
своём `dependsOn`: `init()` нечего ждать.

`dispose` дожидается сборки в полёте и освобождает то, что она построила. Сборка, не успевшая к
дедлайну, бросается, как любой другой просроченный шаг, а её результат закрывается сразу, как только
придёт.

В виджете `CobaltAsyncBuilder` показывает `loading`, пока первый экран строит объект, и рисует сразу —
на каждом следующем:

```dart
CobaltAsyncBuilder<SearchEngine>(
  loading: const Center(child: CircularProgressIndicator()),
  errorBuilder: (context, error, retry) => RetryView(onRetry: retry),
  builder: (context, engine) => SearchScreen(engine: engine),
)
```


Чтобы он был готов до открытия экрана, прогрейте его. `warmUp` запускает все сборки из списка сразу,
не на пути старта; каждая — та же сборка, что запустил бы `getAsync`, поэтому экран, который попросит
в это время, дождётся её, а не начнёт вторую:

```dart
unawaited(scope.warmUp(const [CobaltKey(SearchEngine)]));
```

Все ключи проверяются до начала сборок, а упавшие сборки не останавливают остальные — они приходят
вместе как `CobaltWarmUpError`. Во Flutter `CobaltAppScope(warmUp: [...])` делает это сразу после
подъёма графа, за приложением, а не за `loading`, и отправляет сбой в `FlutterError.reportError`.


### Новая сборка на каждый вызов

Когда каждому вызывающему нужен свой экземпляр, а его сборка чего-то дожидается — запрос, который
открывает своё соединение, отчёт, собираемый по требованию, — зарегистрируйте async-транзиент и
читайте его через `getAsync`:

```dart
class ReportFactory implements CobaltAsyncFactory<Report> {
  const ReportFactory();

  @override
  Future<Report> create(CobaltResolver resolver) =>
      resolver.get<ReportService>().assemble();
}

scope.registerAsyncTransient<Report>(const ReportFactory());

final report = await scope.getAsync<Report>();
```

Каждый вызов строит новый экземпляр, который скоуп не удерживает: им владеет и его закрывает
вызывающий. Параллельные вызовы не делят одну сборку. `init()` его никогда не строит, поэтому его
можно зарегистрировать и после, а async-синглтон не может назвать его в своём `dependsOn`. Его фабрика
может дождаться ленивой регистрации через `getAsync`, а сборка, которая через свои `await` просит
собственный ключ, — это `CobaltCycleError`, а не зависание. Синхронное чтение — `get`, `getOrNull`,
`getAll` — бросает `CobaltAsyncTransientError` с подсказкой про `getAsync`. В тесте его заменяет
синхронный дублёр через `CobaltOverride.transient` или асинхронный через
`CobaltOverride.asyncTransient`.

`CobaltAsyncBuilder<Report>` ждёт его в дереве виджетов, показывая тем временем `loading`; каждый
`retry` строит новый экземпляр. Виджет его не закрывает, поэтому так подходит транзиент, которому
нечего освобождать; тот, что держит ресурс, закрывает код, который им пользуется.

В виджете вызывайте `context.cobaltAsync` один раз — из `initState` или из события — и храните
future: каждый вызов строит ещё один экземпляр.

---

## 9. Значения, приходящие с места вызова

Половина объекта приходит из графа, половина — от того, кто его строит:

```dart
class CounterFactory implements CobaltParamFactory<Counter, String> {
  const CounterFactory();

  @override
  Counter create(CobaltResolver resolver, String sessionId) =>
      Counter(resolver.get<CounterStorage>(), sessionId);
}

scope.registerParamFactory<Counter, String>(const CounterFactory());

final counter = scope.getWithParam<Counter, String>('alice');
```

Параметр один. Если нужно больше, складывайте их в запись — именованную, чтобы место вызова
осталось читаемым:

```dart
typedef EditorArgs = ({int id, String title, bool draft});

class EditorFactory implements CobaltParamFactory<Editor, EditorArgs> {
  const EditorFactory();

  @override
  Editor create(CobaltResolver resolver, EditorArgs args) =>
      Editor(resolver.get<Notes>(), id: args.id, title: args.title, draft: args.draft);
}

scope.getWithParam<Editor, EditorArgs>((id: 7, title: 'draft', draft: true));
```

Тип параметра проверяется на вызове, а не внутри вашей фабрики: неверный тип даёт
`CobaltParamTypeError` с ключом, ожидаемым типом и тем, что пришло. Законный подтип принимается,
потому что проверяется значение, а не литерал типа.

Резолв параметризованной регистрации обычным `get<T>()` бросает `CobaltParamRequiredError` —
аргументу неоткуда взяться.


### Асинхронная сборка

Когда для сборки нужно что-то дождаться — документ, загруженный по id, сессия, открытая для одного
аккаунта, — зарегистрируйте async-фабрику и читайте её через `getAsyncWithParam`:

```dart
class DocumentFactory implements CobaltAsyncParamFactory<Document, int> {
  const DocumentFactory();

  @override
  Future<Document> create(CobaltResolver resolver, int id) =>
      resolver.get<DocumentStore>().load(id);
}

scope.registerAsyncParamFactory<Document, int>(const DocumentFactory());

final document = await scope.getAsyncWithParam<Document, int>(42);
```

Каждый вызов строит новый экземпляр, скоуп его не удерживает — им владеет вызывающий. `init()` его
никогда не строит, поэтому регистрировать можно и после `init()`, а ждать его в `dependsOn` нечего.
Фабрика может дождаться ленивой регистрации через `getAsync`, а сборка, которая через свои `await`
просит собственный ключ, — это `CobaltCycleError`, а не зависание. `getWithParam` на ней бросает
`CobaltAsyncParamError`; `getAsyncWithParam` на обычной параметризованной регистрации просто
возвращает то же, что `getWithParam`. В тесте такую регистрацию подменяет `CobaltAsyncParamOverride`.

---

## 10. Опциональные зависимости

```dart
class ReportFactory implements CobaltFactory<Report> {
  const ReportFactory();

  @override
  Report create(CobaltResolver resolver) =>
      Report(resolver.get<Clock>(), resolver.getOrNull<Telemetry>());
}
```

`getOrNull` отдаёт null только на «не зарегистрировано». Async-синглтон, спрошенный до `init()`,
по-прежнему бросает, и параметризованная регистрация без аргумента — тоже: «не готово» и «нет вовсе»
разные факты, и схлопывание их превращает ошибку порядка старта в значение, которое читается как
отсутствие.

---

## 11. Один граф, несколько сборок

Пропустите это, пока одной сборке действительно не понадобится другая реализация, чем другой. До тех
пор у вашего графа ровно одно окружение, и ничего отсюда не применяется.

`CobaltEnvironment.matches` — обычный публичный API, поэтому выбор — это `if`:

```dart
class AppScope implements CobaltScopeBuilder {
  const AppScope(this.environment);

  final CobaltEnvironment environment;

  @override
  void build(CobaltScope scope) {
    scope.registerLazySingleton<EventLog>(const EventLogFactory());

    if (environment.matches(const {'dev', 'test'})) {
      scope.registerLazySingleton<ApiClient>(const FakeApiClientFactory());
    }
    if (environment.matches(const {'prod', 'stage'})) {
      scope.registerLazySingleton<ApiClient>(const LiveApiClientFactory());
    }
  }
}
```

`dev`, `stage`, `prod` и `test` — константы, а не закрытое множество: `CobaltEnvironment('canary')`
ведёт себя точно так же. Наследуйте класс и переопределяйте `matches`, чтобы активировать несколько
сразу или сопоставлять не по имени.

Эти ветки здесь никто за вас не проверяет. Два `if`, оба истинные, регистрируют один ключ дважды и
бросают на старте; два ложных оставляют тип незарегистрированным, и первый резолв падает, сообщая
об этом. Это и есть размен данного режима — другой отвергает оба случая на сборке.

---

## 12. Наблюдение за графом

Наблюдатели видят появление скоупов, построение инстансов, завершение старта, падение разбора.
Передавайте их туда, где создаётся граф; каждый скоуп, поднятый ниже, их наследует.

```dart
final app = await CobaltApplication.start(
  root: const AppScope(),
  observers: [CobaltLogObserver(const CobaltPrintLogSink())],
);
```

`CobaltPrintLogSink` пишет в stdout — правильный дефолт вне приложения; `CobaltDeveloperLogSink`
(`dart:developer`) — тот, что для Flutter-приложения. `push(name, observers: [...])` добавляет
наблюдателей одному поддереву.

В колбэки приходят `CobaltScopeRef` и `CobaltKey` — описатели, а не живые объекты, — и исключение из
колбэка проглатывается: наблюдение не должно ломать наблюдаемое. Резолв не логируется: попадание в
кэш — горячий путь, а видеть стоит **построение** инстанса. Каждая сборка засекается: за
`onInstanceCreated` следует `onInstanceBuilt` с её длительностью — всё время от вызова фабрики, включая
вложенные сборки и каждый `await`, — и наблюдатели журнала пишут её в ту же строку.

Перед ним `onInstanceSelfTime` сообщает, сколько из этого сборка потратила на себя, без сборок, которых
она ждала; запись журнала несет это как `selfTook`. Именно это число находит медленное: полное время
класса, который резолвит медленную зависимость, почти целиком время зависимости.

`CobaltLogObserver` по умолчанию оставляет `debug` и выше (`minimumLevel`); записи о каждом экземпляре —
`trace`, чтобы большой граф не заваливал журнал. То, что он отбрасывает, даже не форматируется — уровень
спрашивается до того, как запись создана, — так что подключённый журнал почти ничего не стоит на сборку,
пока уровень не понижен. Собственный `CobaltRecordingObserver` получает то же, переопределив
`accepts(level)`.

### На что ушел старт

`CobaltStartupObserver` собирает шаги bootstrap и то, что старт строит в корневом скоупе (eager- и
async-синглтоны), и сводит это в отчет, когда старт вернулся:

```dart
final startup = CobaltStartupObserver();
final app = await CobaltApplication.start(
  root: const AppScope(),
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

Сборку, которая в основном ждет, ускорять бесполезно: смотрите, чего она ждет. Ленивый синглтон,
который экран строит позже, в старт не входит. Во Flutter передайте наблюдателя в `observers:`
`CobaltAppScope` и прочитайте `report`, когда покажется первый экран.

### Куда это отправить

| Пакет | Форма |
|---|---|
| `cobalt_talker` | наблюдатель, свой цветной тип лога на семейство событий |
| `cobalt_logging` | sink поверх `logging` с dart.dev |
| `cobalt_logger` | sink поверх `logger` |

Всё остальное — один колбэк, поэтому ни один логгер не остаётся за бортом из-за отсутствия пакета:

```dart
CobaltLogObserver(CobaltLogSink.from((r) => myLogger.debug(r.message)))
CobaltLogObserver(CobaltLogSink.from((r) => gelf.send(r.toStructured())))
```

Запись — не просто строка: в ней `level`, `scope`, `key`, `error`, `stackTrace` и `kind`, причём
`kind` — значение (`CobaltEventKind.scopeInitFailed`), а не предложение, которое пришлось бы
разбирать.

### Крашрепортинг — другая форма

Отчёт делает полезным не исключение, а то, что граф делал перед этим.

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

След — кольцо из 20 записей, копящееся на всех уровнях, включая поинстансные, которые лог-sink
отбрасывает. Порог — `error`, а не `warning`: упавший разбор действительно означает утечку, но
дёргать платный сервис на каждую заминку — верный способ добиться, чтобы отчёты перестали читать.
Понижается через `reportAt`.

### На экране, пока приложение работает

```dart
final log = CobaltInspectorLog();

// observers: [log]

CobaltInspectorScreen(log: log, scope: context.cobaltScope)
```

Три вкладки: живое дерево скоупов с временем жизни каждой регистрации и её владельцем; то, что
действительно построено, — со временем каждой сборки, медленные отмечены; и всё, о чём сообщили, — с поиском и паузой. Открытие дерева ничего не
строит: материализовать ленивый синглтон ради показа значило бы изменить то, на что вы пришли
посмотреть.

---

## 13. Тесты

Первое, что надо знать, — это ловушка, а не API. `testWidgets` выполняет своё тело в fake-async
зоне, где `Future.delayed` в инициализаторе не завершается никогда. **Стройте граф в `setUp`**, а
утверждения обо всём графе держите в обычном `test`.

```dart
late CobaltScope scope;

setUp(() async {
  scope = await cobaltTestScope(root: const AppScope());
});
```

`cobaltTestScope` и `cobaltTestRoot` разбираются вместе с тестом — это как раз та часть, которую легко
забыть, а забытая она не падает, а протекает в следующий тест.

### Проверка, что граф полон

**Здесь это важнее, чем где-либо ещё.** Рукописная фабрика резолвит внутри `create`, поэтому
статически не видно, что она попросит: пропущенная регистрация — отказ в рантайме, и всплывёт он на
том экране, который первым до неё дойдёт. Единственная проверка — прогон графа:

```dart
await expectGraphResolves(scope);
```

Он сообщает про каждый ключ, который не смог построить, а не про первый. Он терминален: резолв **и
есть** проверка, поэтому после него каждый ленивый синглтон построен, а порядок разбора другой.
Держите его в отдельном тесте.

Параметризованную регистрацию без значения не зарезолвить, поэтому она попадает в отчёт поимённо
как `unchecked`, а не пропускается молча. Дайте ей образец, чтобы покрыть и её:

```dart
await expectGraphResolves(scope, params: {CobaltKey(Counter): 'alice'});
```

Заводите этот тест с первого дня графа в Manual Mode. Это то, что другой режим получает от
компилятора.

### Форма графа

Полнота говорит, что граф резолвится; снимок — что он выглядит так же, как раньше. `describeGraph`
выводит регистрации каждого скоупа — вид, подмены, декораторы, — ничего не строя, а
`expectGraphSnapshot` сравнивает это с файлом рядом с тестами:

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

Добавленная регистрация, изменённое время жизни или новый декоратор роняют тест с диффом, так что
изменение читается на ревью, а не обнаруживается на устройстве. Принять его — значит перезаписать
файл (`COBALT_UPDATE_SNAPSHOTS=1 flutter test` или `update: true`) и закоммитить. Снимок, которого
ещё нет, тоже роняет тест, а не создаётся молча: в CI такой тест ничего бы не проверял. Чтению и
записи файла нужна файловая система; в вебе сравнивайте `describeGraph(scope)` со строкой.

Ключ может скрывать, что он строит: `ApiClient` — это `FakeApiClient` в одной сборке и `LiveApiClient`
в другой. Снимок показывает это, если фабрика сообщает, — `ApiClient — lazySingleton, as
LiveApiClient`, — и перечисляет, что скоуп принял, то есть шаги бутстрапа, которые выполнил старт, —
`adopted: BindPlatform, ReportCrashes`. С одним снимком на окружение в ревью видно, чем сборки
отличаются:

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

По файлу на окружение — `test/snapshots/dev.txt`, `prod.txt`; все окружения проверяются до того,
как что-то упадёт, и ошибка называет каждое, которое изменилось. В `examples/notes_app` их четыре.

`describeGraphMermaid(scope)` рисует те же факты как диаграмму Mermaid — скоупы вложенными
подграфами, регистрации прямоугольниками — для блока `mermaid`, который GitHub отображает в README
или пул-реквесте.

Сгенерированные фабрики всегда сообщают, что строят. Написанная руками сообщает, реализовав
`CobaltDescribedFactory`; без этого строка выглядит как раньше.

### Подмена

Отдайте замену скоупу, которому принадлежит ключ. Override регистрируется первым, в момент создания
скоупа, а настоящая регистрация того же ключа потом пропускается, а не падает как дубликат, — поэтому
замену получает каждая фабрика этого скоупа:

```dart
final scope = cobaltTestRoot(
  overrides: [CobaltOverride<Clock>.value(FixedClock(DateTime(2026)))],
)..runBuilder(const AppScope());
```

`.value` принимает готовый объект, `.lazy` и `.transient` — фабрику, `.asyncSingleton`, `.lazyAsync`
и `.asyncTransient` — асинхронную фабрику, `CobaltParamOverride<T, P>` — параметризованную. Тот же
список принимают `cobaltTestScope(overrides:)` и `CobaltApplication.start(overrides:)`;
`CobaltAppScope(overrides: () => [...])` принимает функцию, которую вызывает на каждом старте, чтобы
рестарт не получил значение, уже закрытое прошлым графом. В приложении это флейвор или debug-меню.
Подмена никогда не бывает тихой: наблюдатели получают `onRegistrationOverridden`, а `overriddenKeys`
перечисляет подменённое.

Асинхронные формы строят замену в скоупе так же, как одноимённая регистрация. `.asyncSingleton`
строится во время `init()` и принимает `dependsOn` и `dispose`, поэтому дублёр по-прежнему ждёт то,
что ему нужно:

```dart
overrides: [
  CobaltOverride<Database>.asyncSingleton(
    const InMemoryDatabaseFactory(),
    dependsOn: {const CobaltKey(Settings)},
  ),
],
```

`.lazyAsync` строится только первым `getAsync`, а `.asyncTransient` — каждым. Если поставить такую
подмену вместо зависимости, которую потребитель берёт синхронным `get`, старт упадёт, что бы ни
говорил `dependsOn` потребителя; такую зависимость подменяют через `.value` или `.asyncSingleton`.

`CobaltScopeWidget`, scoped-виджеты и каждый маршрут, владеющий флоу, тоже принимают `overrides` —
функцией, которая вызывается при каждом создании их скоупа. Так в виджет-тесте монтируют один экран
с двойником на месте. Они подменяют то, что регистрирует этот скоуп; ключ, которым владеет предок,
подменяется у предка, а попытка сделать это в дочернем скоупе падает с именем владельца.

Дорогой eager-синглтон регистрируйте через `registerEagerSingleton`. Значение, отданное в
`registerSingleton`, существует раньше, чем скоуп может отказаться, поэтому под override оно
удерживается и закрывается вместе со скоупом, но не резолвится; `registerEagerSingleton` даёт скоупу
построить его самому — и не строить.

Указывайте аргумент типа. Внутри списка Dart выводит его как `Object`, и скоуп отвергает такой
override сразу при создании. Записанный отдельно, он выводит тип замены — `FixedClock`, а не
`Clock`, — и `runBuilder` сообщает об override, который ничего не заменил.

Затенение из дочернего скоупа — второй способ, тот, которым в продакшене живут сессии и флоу:

```dart
final child = scope.pushForTest()
  ..registerSingleton<Clock>(FixedClock(DateTime(2026)));
```

Оно достаёт только до того, что резолвится из дочернего скоупа: **фабрика выполняется на скоупе,
которому принадлежит её собственная регистрация**, и потребитель, зарегистрированный выше, получает
настоящую зависимость. `ownerOf<T>()` отвечает раньше, чем тест:

```dart
expect(scope.ownerOf<Greeter>(), same(scope.root));   // принадлежит корню — подменять там
```

### Фикстуры

```dart
final scope = cobaltTestRoot()
  ..registerLazySingleton<Clock>(FnFactory((_) => FixedClock(DateTime(2026))))
  ..registerSingleton<Config>(const Config())
  ..registerAsyncSingleton<Db>(AsyncFnFactory((_) async => Db()))
  ..registerParamFactory<Counter, String>(FnParamFactory((_, id) => Counter(id)));

await scope.init();
```

Эти четыре избавляют от класса-фабрики на каждую заглушку. Async-регистрации обязаны существовать
**до** `init()` — поэтому фикстуры кладутся в свежий корень, а не в уже запущенный скоуп.

`DisposeRecorder` — фикстура для утверждений о разборе, с журналом на инстанс, а не общим: скоуп,
разобравшийся после своего теста, не сможет отчитаться в следующий.

```dart
final recorder = DisposeRecorder();
scope.registerLazySingleton<Disposable>(recorder.factory('cache'));
scope.get<Disposable>();

await scope.dispose();
expect(recorder.entries, ['cache']);
```

`CapturingObserver` собирает события для утверждений о том, что граф делал.

### Виджет-тесты

`cobalt_test_flutter` несёт два хелпера, у которых очевидное написание — неверное:

```dart
await settle(tester);                    // не pumpAndSettle: он крутится вечно на индикаторе загрузки
final scope = mountedRootScope(tester);  // граф приложения, из-под билдера MaterialApp
```

`examples/testing_patterns` — пакет, весь смысл которого в его каталоге `test/`.

---

## 14. Ошибки, о которых стоит знать заранее

Каждая найдена дорого — в этом репозитории или в приложениях, ради которых он писался.

- **Нет `expectGraphResolves` в наборе.** В этом режиме полноту графа больше не проверяет ничто.
  Пропущенная регистрация уезжает в релиз и падает на экране.
- **Построение графа внутри `testWidgets`.** Fake-async, ничего не завершается, таймаут, которому
  нечего предъявить. `setUp`.
- **Подмена ниже потребителя.** Фабрика выполняется на скоупе-владельце. `ownerOf<T>()` скажет об
  этом раньше, чем ассерт.
- **Фабрика, которая захватывает вместо того, чтобы резолвить.** Читайте зависимости из `resolver`,
  переданного в `create`, а не из переменных в месте, где фабрика написана, — иначе второй старт
  переиспользует объекты первого графа.
- **Резолв внутри `CobaltScopeBuilder.build`.** Он выполняется, пока скоуп ещё описывается.
  Регистрируйте там, резолвьте позже.
- **`bootstrap` как хранимый список**, когда корнем владеет `CobaltAppScope`. Шаги держат ресурсы;
  рестарт обязан получить новые. Передавайте функцию.
- **`BlocProvider(create:)` для блока, которым владеет скоуп.** Два владельца, и виджет успевает
  первым. `BlocProvider.value`.
- **`ChangeNotifier` или `Cubit`, зарегистрированный без объявления закрываемости.** Построен,
  использован, никогда не закрыт, молча. `implements Disposable`, `with CobaltBloc` или `dispose:`.
- **Старый `dart` первым в PATH.** Ломается негромко и не там. Проверяйте `dart --version`, прежде
  чем верить прогону.

---

## 15. Когда добавлять генератор

Ничего из написанного выбрасывать не придётся. Сгенерированный контейнер — такой же
`CobaltScopeBuilder`, как те, что выше, поэтому он композируется с уже написанным:

```dart
class AppScope implements CobaltScopeBuilder {
  const AppScope();

  @override
  void build(CobaltScope scope) {
    CobaltRoot().build(scope);          // то, что нашёл генератор
    scope.registerSingleton<Config>(config); // то, о чём он знать не может
  }
}
```

Три вещи окупают шаг сборки, когда граф разрастается:

- **полнота, проверенная на сборке**, а не через `expectGraphResolves` на тестах;
- **property injection**, опустошающий конструкторы, доросшие до пяти и более зависимостей;
- **двадцать три правила линтера**, которые ловят ошибки из §14 прямо в редакторе.

Что остаётся ровно как есть: скоупы, разбор, две фазы, параметризованные регистрации,
наблюдаемость, тесты. [GUIDE_CODEGEN.ru.md](GUIDE_CODEGEN.ru.md) продолжает отсюда, а
[MIGRATION.ru.md](MIGRATION.ru.md) — про приход с `get_it` или `injectable`.
