<p align="center">
  <a href="GUIDE_CODEGEN.md">English</a> · <a href="GUIDE_CODEGEN.ru.md">Русский</a> · <a href="GUIDE_CODEGEN.zh-CN.md">中文</a> · <a href="GUIDE_CODEGEN.ko.md">한국어</a>
</p>

> Перевод [GUIDE_CODEGEN.md](GUIDE_CODEGEN.md). Канонический текст — английский: при расхождении верен он.

# Code-Gen Mode

Cobalt с генератором: вы размечаете классы, `build_runner` пишет контейнер, и граф проверяется до
того, как соберётся. На выходе — обычный Dart, не использующий ничего, кроме публичного API `cobalt`:
его можно прочитать, и всё в нём можно было бы написать руками.

Это стоящий инвариант проекта, и у него есть практическое следствие, которым вы будете
пользоваться: сгенерированный контейнер — такой же `CobaltScopeBuilder`, как любой другой, поэтому
рукописные регистрации композируются с ним в одном графе. Ничего здесь не «всё или ничего».

Что покупает шаг сборки и о чём в основном этот документ:

- **граф проверяется на сборке** — зависимость, которую никто не регистрирует, валит сборку, называя
  все пробелы разом, вместо того чтобы упасть на том экране, который первым до неё дойдёт;
- **property injection** — поля `late final`, заполняемые сгенерированным миксином, так что у класса
  с пятью зависимостями пустой конструктор;
- **двадцать три правила линтера**, которые ловят остальное в редакторе.

Если ничего из этого не нужно или вы постепенно мигрируете существующий контейнер — всё работает и
без генератора: [GUIDE_MANUAL.ru.md](GUIDE_MANUAL.ru.md).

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

**Для первого приложения прочитайте разделы 1, 2, 7 и 8:** установка, аннотации, запуск приложения,
чтение в виджете. [`examples/hello`](examples/hello) — ровно это, в одном файле. Остальное — когда
понадобится: каждый раздел отвечает на один вопрос.

**Дальше по порядку:** свой скоуп (запись «Сессионный скоуп» в галерее и
[раздел 9](#9-скоупы-которые-кончаются-раньше-приложения)), затем тест с подменой зависимости
([`examples/testing_patterns`](examples/testing_patterns) и [раздел 18](#18-тесты)).
[`examples/codegen_basics`](examples/codegen_basics) показывает, что еще умеет генератор: property
injection, декоратор, скоуп на экран.

1. [Установка](#1-установка)
2. [Первый сгенерированный граф](#2-первый-сгенерированный-граф)
3. [Что выходит на выходе](#3-что-выходит-на-выходе)
4. [Property injection](#4-property-injection)
5. [Граф обязан быть полным](#5-граф-обязан-быть-полным)
6. [Композиция поверх сгенерированного корня](#6-композиция-поверх-сгенерированного-корня)
7. [Запуск Flutter-приложения](#7-запуск-flutter-приложения)
8. [Чтение из графа в виджете](#8-чтение-из-графа-в-виджете)
9. [Скоупы, которые кончаются раньше приложения](#9-скоупы-которые-кончаются-раньше-приложения)
10. [Как закрывается то, что вы зарегистрировали](#10-как-закрывается-то-что-вы-зарегистрировали)
11. [Работа, которая обязана завершиться до старта](#11-работа-которая-обязана-завершиться-до-старта)
12. [Значения, приходящие с места вызова](#12-значения-приходящие-с-места-вызова)
13. [Опциональные зависимости](#13-опциональные-зависимости)
14. [Типы, которые написали не вы](#14-типы-которые-написали-не-вы)
15. [Один граф, несколько сборок](#15-один-граф-несколько-сборок)
16. [Плагин линтера](#16-плагин-линтера)
17. [Наблюдение за графом](#17-наблюдение-за-графом)
18. [Тесты](#18-тесты)
19. [Ошибки, о которых стоит знать заранее](#19-ошибки-о-которых-стоит-знать-заранее)

---

## 1. Установка

Рантайм уезжает в приложение, генератор — никогда.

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

**Пол здесь тот же, что и в другом режиме**, поэтому приложение на Flutter 3.38 может начинать
сразу отсюда, а не начинать с [GUIDE_MANUAL.ru.md](GUIDE_MANUAL.ru.md) и потом мигрировать.

Вместе с ним приезжает одно следствие: на Flutter 3.38 ваш проект резолвит `analyzer 10.0.1` и
`build_runner 2.15.1`, потому что Flutter там пиннит `meta 1.17.0`, а анализатор новее просит
`^1.18.0`. На свежем Flutter резолвится 12.1.0, и сгенерированный код в обоих случаях один и тот же.
Вся строка — в разделе **Требования** в [docs/OVERVIEW.ru.md](docs/OVERVIEW.ru.md#требования).

Пакет на чистом Dart — CLI, сервер, пакет без виджетов — выбрасывает `cobalt_flutter` и
`cobalt_test_flutter`. Рантайму Flutter не нужен нигде.

Аннотации приезжают вместе с `cobalt`, который их реэкспортирует, поэтому одного импорта достаточно:

```dart
import 'package:cobalt/cobalt.dart';
```

Опционально и только если нужно: `cobalt_go_router`, `cobalt_bloc`, `cobalt_inspector` и один из
`cobalt_talker` / `cobalt_logging` / `cobalt_logger`.

---

## 2. Первый сгенерированный граф

Разметьте классы. Зависимости — это параметры конструктора, а что чем резолвится, вычисляет
генератор.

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

`@cobaltInject` — ленивый синглтон: строится при первом резолве, удерживается скоупом. У остальных
времён жизни свои константы, а полная форма принимает всё прочее:

| Аннотация | Время жизни |
|---|---|
| `@cobaltInject` | ленивый синглтон |
| `@cobaltSingleton` | eager-синглтон, строится вместе с графом |
| `@cobaltTransient` | новый инстанс на каждый резолв, не удерживается никем |

```dart
@CobaltInject(exposeAs: ApiClient, name: 'live', dispose: closeClient)
class LiveApiClient implements ApiClient { ... }
```

`exposeAs` регистрирует класс под интерфейсом — так потребитель зависит от `ApiClient`, а не от
реализации. `name` — квалификатор, поэтому вторая регистрация того же типа законна и читается через
`get<Logger>(name: 'audit')`.

Корень называется один раз, в любом месте пакета:

```dart
@CobaltScopeRoot(name: 'app')
class AppScope {
  const AppScope();
}
```

Дальше — генерация:

```bash
dart run build_runner build
```

Во время работы — `dart run build_runner watch`. Вывод коммитьте: CI перегенерирует и падает на
диффе, и так устаревший сгенерированный код ловится, а не уезжает в релиз.

**Один корень на пакет.** `cobalt_container` агрегирует весь пакет в единственный `CobaltRoot`;
два `@CobaltScopeRoot` в одном пакете — ошибка генерации. Значит два независимых сгенерированных
графа требуют двух пакетов — ровно поэтому примеры в этом репозитории отдельные пакеты, а не папки.

---

## 3. Что выходит на выходе

`lib/cobalt.g.dart`, и его стоит прочитать один раз, чтобы режим перестал быть чёрным ящиком:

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

До 1.7.0 они назывались `$CobaltRootScope`, `$cobaltRootScopeName` и `$startCobalt`; генератор пишет
эти имена как устаревшие псевдонимы до 2.0. `CobaltRoot` наследует `CobaltRootBuilder`, поэтому несет имя из
`@CobaltScopeRoot`, а при наличии bootstrap-шагов и метод `bootstrap()`, который их отдает; как ими
пользоваться, показано в [§7](#7-запуск-flutter-приложения).

Здесь они для читаемости опущены, но в настоящем файле каждое импортированное имя носит префикс,
выведенный из хеша URL библиотеки: `_i178.CobaltFactory`. Именно хеш, а не счётчик, — чтобы
добавление одного импорта не перенумеровало все остальные и не превратило правку в одну строку в
дифф на весь файл.

Четыре свойства этого вывода сознательны:

- **Приватные const-классы-фабрики, а не замыкания.** `const`-фабрика не носит захваченного
  состояния, поэтому второй старт не может переиспользовать объекты первого графа.
- **Регистрации в топологическом порядке**, вычисленном на сборке. Инъектируемые поля тоже рёбра,
  поэтому блок всегда регистрируется после того, что он инъектирует.
- **Ни рефлексии, ни сканирования в рантайме.** Что лежит в файле — то и есть весь граф.
- **`cobaltBootstrapSteps` — геттер**, а не хранимый список, поэтому рестарт получает свежие шаги — см.
  [§11](#11-работа-которая-обязана-завершиться-до-старта).

Генератор форматирует свой вывод той же версией `dart_style`, которой пользуется ваша проверка
формата, — расходиться им негде.

---

## 4. Property injection

Классу с пятью зависимостями не нужны пять аргументов конструктора. Объявите поля и подмешайте то,
что генератор напишет рядом:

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

Три вещи делают это надёжным, а не магическим:

- Поля `late final`, то есть **пишутся один раз** — повторное присваивание даёт `LateError`.
- Они могут быть **приватными**: сгенерированный миксин — `part` той же библиотеки и потому их
  видит.
- Они — **рёбра графа** наравне с остальными, поэтому участвуют и в упорядочивании, и в проверке
  полноты.

Директиву `part` и `with _$ClassName` пишете вы. Забудете миксин — `cobalt_missing_injection_mixin`
скажет об этом в редакторе; поставите `@injected` на класс, который контейнер не регистрирует, —
скажет уже `cobalt_injected_field_needs_an_injectable`, потому что чинятся эти две ошибки по-разному.
Quick fix первого правила заодно дописывает директиву `part`, если ее нет.

---

## 5. Граф обязан быть полным

Ради этого шаг сборки и нужен. Зависимость, которую никто не регистрирует, валит сборку, называя все
пробелы разом, а не по одному на пересборку:

```
The graph is missing 2 registrations.
  CatalogService requires Repository<User>
  ApiGateway requires HttpClient in dev, test
Annotate the classes that provide them with @CobaltInject, or name them in
@CobaltScopeRoot(provides: [...]) when something outside the generated container
registers them.
```

Зависимостями считается всё: параметры конструктора, `@injected`-поля и `@CobaltInit(dependsOn:)`.
Квалификатор `@Named` входит в ключ, поэтому запрос `@Named('audit') Logger` там, где есть только
безымянный `Logger`, — это пробел. Каждое окружение проверяется отдельно, поэтому `dev`-регистрация
не удовлетворит зависимого, который работает и в `prod`.

Отвергается на сборке и остальное: дубликаты одного ключа, циклы зависимостей (с указанием цикла),
два `@CobaltScopeRoot` в пакете и `@CobaltInject` на абстрактном классе или на классе без публичного
генеративного конструктора.

**Generic-класс** сам перечисляет инстанциации, которые регистрирует, по одной регистрации на каждую:

```dart
@CobaltInject(instantiations: [Cache<Note>, Cache<User>])
class Cache<T> {
  Cache(this.store);
  final Store<T> store;
}
```

Так регистрируются `Cache<Note>` и `Cache<User>`, и каждая собирается со своим `Store<Note>` или
`Store<User>`. `name`, `lifetime`, `dispose` и окружения относятся к каждой из них. Generic-класс без
`instantiations` дает ошибку сборки: ничто не говорит, какие инстанциации регистрировать. В каждой
записи все аргументы типа выписаны явно (голый `Cache` читается как `Cache<dynamic>` и отвергается).
`exposeAs` пишется без аргументов типа: `exposeAs: Store` при `Cache<T> implements Store<T>`
регистрирует каждую инстанциацию под своим `Store<Note>`, `Store<User>`.

Поля `@injected` работают так же. Класс подмешивает сгенерированный миксин со своими параметрами
типа, и каждая инстанциация читает поле со своими аргументами типа:

```dart
@CobaltInject(instantiations: [Cache<Note>, Cache<User>])
class Cache<T> with _$Cache<T> {
  Cache();

  @injected
  late final Store<T> store;
}
```

`Cache<User>` читает `Store<User>`, и если `Store<User>` никто не регистрирует, сборка падает только
для `Cache<User>`.

Во всём остальном дженерики работают. `Repository<User>` и `Repository<Order>` — две отдельные
регистрации, потому что `CobaltKey` строится из `Type`, а это разные типы.

Границу стоит назвать честно: проверка покрывает то, что генератор сгенерировал. Рукописная фабрика
резолвит внутри `create`, поэтому статически не видно, что она попросит, — для таких проверкой
служит `expectGraphResolves` из `cobalt_test`, см. [§18](#18-тесты).

---

**Рукописная регистрация, скомпонованная вокруг контейнера, подчиняется тому же правилу.** Ленивая
может стоять выше `CobaltRoot().build(scope)` и всё равно отрезолвит то, что зарегистрировал
генератор; жадная — нет, и ошибка это скажет: назовёт недостающий тип и добавит, что скоуп ещё
собирается.

## 6. Композиция поверх сгенерированного корня

Генератор видит только аннотации своего пакета. Всё прочее — значение из `--dart-define`, объект,
которому нужен сам скоуп, провайдер из чужого пакета — кладётся в билдер, оборачивающий
сгенерированный:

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

Обёртка, а не регистрация после возврата из `startCobalt()`, — это то, что держит их внутри фазы 1:
зарегистрированы до запуска async-инициализаторов, а не приколочены после того, как граф уже поднят.

Теперь скажите об этом проверке полноты, иначе она сочтёт их отсутствующими:

```dart
@CobaltScopeRoot(name: 'app', provides: [SessionManager, CobaltEnvironment])
class AppScope {
  const AppScope();
}
```

Обещание ничего не регистрирует — оно только говорит, что это сделает кто-то другой.
`CobaltProvided(Logger, name: 'audit')` обещает именованную. Пообещать и не зарегистрировать — значит
вернуться к отказу в рантайме: этот список ваше утверждение, а не то, что генератор может проверить.

Вместо генератора его проверяет скоуп, когда builder отработал: обещанный тип, который никто не
зарегистрировал, приходит наблюдателям как `onPromiseBroken`, то есть предупреждение в логе и в
`cobalt_inspector`, а в debug-сборке еще и в консоли IDE. Это не ошибка, потому что тест, который
запускает `startCobalt()` или `CobaltRoot` без обертки, нарушает обещание намеренно.

---

## 7. Запуск Flutter-приложения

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

`bootstrap` — функция, а не список, и генератор эмитит `cobaltBootstrapSteps` геттером по той же причине:
шаги держат ресурсы, и рестарт обязан получить новые.

Без собственной обертки сгенерированный root несет и то и другое. Скоуп берет имя из
`@CobaltScopeRoot` без `rootName`, а `bootstrap()` при каждом вызове отдает новые шаги:

```dart
builder: CobaltAppScope.builder(
  root: const CobaltRoot(),
  bootstrap: const CobaltRoot().bootstrap,
),
```

Имя подхватывается само, а шаги нет, поэтому виджет-тест, который поднимает приложение без
`bootstrap`, по-прежнему стартует без них. В debug-сборке `CobaltAppScope` печатает напоминание, если
root со шагами стартует без них; `bootstrap: () => const []` говорит, что так задумано.

`CobaltAppScope.of(context).restart()` пересобирает граф — тот же вызов повторяет упавший старт.

Вне Flutter всё сводится к `await startCobalt()`.

`startCobalt(initTimeout: ...)` ограничивает фазу 1 — по истечении старт падает с
`CobaltInitTimeoutError`, где названо, что не успело построиться. Подробности — в Manual Mode, раздел 8.

---

## 8. Чтение из графа в виджете

```dart
final repository = context.cobalt<Repository>();
final formatters = context.cobaltAll<NoteFormatter>();
final editor = context.cobaltWithParam<NoteEditor, NoteEditorArgs>((id: 7, draft: true));
final scope = context.cobaltScope;
```

Каждый резолвит из **ближайшего** скоупа над виджетом и дальше идёт вверх, поэтому регистрация во
флоу или сессионном скоупе затеняет корневую для всего, что внутри.

Об одном стоит знать до того, как оно случится: `Navigator.push` строит новый маршрут из контекста
навигатора, а не из виджета, который его толкнул. Экран, прекрасно резолвящий на своём месте,
бросит `CobaltNoScopeError`, если тот же виджет открыть пушем, а провайдер, из которого он читал,
живёт **внутри** толкающего экрана. Передавайте скоуп явно или пушьте ниже провайдера.

---

## 9. Скоупы, которые кончаются раньше приложения

Генератор пишет корень, а скоуп короче приложения (сессию, флоу, экран) тогда, когда вы его объявите.
Маркер `@CobaltChildScope` называет скоуп и говорит, с чем он открывается, а `scope:` кладет в него
класс:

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

Из этого генератор пишет `SessionScope`, то есть `CobaltScopeBuilder`, который регистрирует `user` и
`Draft`. Сборка проверяет его так же, как корень: `Draft` может внедрять то, что регистрируют сессия
и приложение, ничто в приложении не может внедрять `Draft`, а пробел роняет сборку с указанием обеих
сторон. Скоуп, который открывается под другим дочерним скоупом, говорит об этом через
`@CobaltChildScope(parent: Session)`; если открыть его под чем-то другим, наблюдатели получат
`onScopeParentMismatch`, предупреждение в логе и в `cobalt_inspector`, еще до первой регистрации,
которой не хватит. Что положить в сессию и когда она кончается, решаете по-прежнему
вы: аннотация не говорит ни того, ни другого.

Значение маркера регистрируется по своему типу. Голый `String`, `int`, `double`, `num` или `bool`
получит каждый класс скоупа, который попросит такой тип, и он затенит безымянный, зарегистрированный
приложением. Дайте ему имя и внедряйте по тому же имени:

```dart
@CobaltChildScope()
class OrderFlow {
  const OrderFlow(@Named('orderId') this.orderId);
  final String orderId;
}
```

`@Named` на поле тоже работает. Значение без имени покажет `cobalt_marker_value_needs_a_name`.

Маркер называется без `Scope`, генератор дописывает его сам; маркер `SessionScope` дал бы
`SessionScopeScope`, и сборка его не примет. Декоратор ставится туда, где зарегистрирована его цель:
в корень, а для класса, который регистрируют только дочерние скоупы, в каждый из них, и внедряет то,
что видно из этого скоупа. Хук добавляется в корне и уже видит то, что строят дочерние скоупы.
`CobaltScopeBuilder`, написанный руками, по-прежнему работает рядом со сгенерированными, через тот же
публичный API.

### Сессия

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

`CobaltScopeHolder` держит одну сессию за раз: `open` закрывает предыдущую, а каждый `open` и
`close` выполняется после вызванных раньше. Поэтому выход, пришедший, пока вход еще запускается,
закроет эту сессию, а не промахнется и не оставит ее открытой.

`open` создает скоуп под приложением, выполняет над ним `SessionScope` и ждет `init()`; если что-то
из этого бросает исключение, скоуп разбирается до того, как ошибка дойдет до вас.

Логаут — это `await scope.dispose()`. Ни один репозиторий не подписывается на сессионный стрим, и ни
один доменный интерфейс не обрастает методом `reset()`, которого он не хотел.

Скоупа из `open` нет в дереве виджетов. Ниже него `context.cobalt<T>()` по-прежнему читает скоуп
приложения, и все, что регистрирует только сессия, падает с `CobaltNotRegisteredError`. Покажите
сессию виджетам, которым она нужна:

```dart
CobaltHeldScope(
  holder: session,
  absent: const SignInScreen(),
  child: const HomeScreen(),
)
```

Новая сессия запускает `child` заново: его состояние и экранные скоупы, открытые под старой сессией,
закрываются и строятся заново для нового пользователя.

Если сессия живет ровно столько, сколько часть интерфейса, пусть ею владеет виджет. Скоуп
открывается, когда виджет монтируется, и закрывается, когда он уходит:

```dart
CobaltScopeWidget(builder: SessionScope(user), child: const HomeScreen())
```

Когда входит другой пользователь, виджет перестраивается с `SessionScope` с другими значениями.
Сгенерированный builder сравнивается по ним, поэтому виджет закрывает старую сессию и открывает новую
для нового пользователя. Builder, написанный руками, читается один раз: дайте виджету
`key: ValueKey(user.id)`.

Значения маркера сравниваются через `==`, поэтому значение без своего `==`, например новый
`User(...)` на каждой перестройке, каждый раз открывает сессию заново, и debug-сборка пишет об этом в
консоль: дайте значению `==` или передавайте его id.

### Экран

```dart
@CobaltChildScope()
class Screen {}

CobaltScopeWidget(
  name: 'counter-screen',
  builder: const ScreenScope(),
  child: const Counter(),
)
```

Создаётся при монтировании, разбирается при размонтировании. Скоуп публикуется только после
`init()`, поэтому даже полностью синхронный граф даёт один кадр `loading`.

Здесь `@cobaltTransient` и оправдывает своё существование: транзиент пересоздаётся на каждый резолв и
не удерживается никем, поэтому собственный скоуп — это то, что даёт ему время жизни и точку разбора.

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
```

Навигация между `summary` и `payment` сохраняет один скоуп. Выход из флоу его разбирает. `identity`
отвечает на единственный вопрос, который роутер решить не может: одно ли это флоу — `/orders/1` и
`/orders/2`.

Таблицу роутов стройте **один раз**, вместе с роутером. Новый экземпляр `CobaltShellRoute` — это
другой флоу с точки зрения go_router, поэтому пересборка списка на каждом кадре разбирала бы скоуп
на каждом кадре.

Вкладки устроены так же — `CobaltStatefulShellRoute` и `CobaltStatefulShellBranch`, — с одной
особенностью: ветка держится **живой**, а не **видимой**. go_router сохраняет навигаторы веток за
экраном, поэтому скоуп вкладки живёт до закрытия шелла, а не до переключения с неё.

---

## 10. Как закрывается то, что вы зарегистрировали

Скоуп освобождает удержанное в обратном порядке **создания**, а не объявления, — именно это различие
баг рукописных контейнеров. В Dart нет структурной типизации, поэтому совпадающего метода
`dispose()` самого по себе недостаточно:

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

Для типа, который вам не изменить — из SDK, из чужого пакета, за базовым классом, — назовите
teardown в аннотации. Она принимает top-level-функцию, потому что аргумент аннотации обязан быть
константой:

```dart
Future<void> closeClient(http.Client client) => client.close();

@CobaltInject(dispose: closeClient)
class ApiClientHolder { ... }
```

`dispose:` что-то значит только у регистрации, которую скоуп удерживает. На `@cobaltTransient` или на
классе с `@CobaltParam` это ошибка сборки, а не колбэк, который никогда не вызовут: транзиент
закрывать не скоупу.

### Flutter-типы, которые выглядят закрываемыми и не являются

`ChangeNotifier.dispose` совпадает с `Disposable.dispose` дословно — и всё равно скоупу невидим.
Скажите об этом:

```dart
@cobaltInject
class Filters extends ChangeNotifier implements Disposable {}
```

Для блоков `cobalt_bloc` — это одна строка:

```dart
@cobaltInject
class CounterCubit extends Cubit<int> with CobaltBloc {
  CounterCubit() : super(0);
}
```

или, где миксин не достанет, `@CobaltInject(dispose: closeBloc)`.

Дальше отдавайте блок в дерево виджетов через `BlocProvider.value` и никогда через
`BlocProvider(create:)`: второй закрывает то, что ему передали, при размонтировании, тогда как скоуп
всё ещё держит объект и на следующем резолве отдаст мёртвый.

`cobalt_registration_is_never_released` ловит всё это в редакторе: зарегистрированный класс с
`dispose()` или `close()`, которых скоуп не видит.

### Когда разбор идёт не так

Он best-effort по замыслу. Упавший шаг записывается, остальные всё равно выполняются; у всего дерева
один дедлайн; скоуп всегда доходит до `disposed`. Несделанное перечисляется в `CobaltDisposeError` —
`failures`, `timeouts`, `hasTimeout`.

Второй `dispose()`, как и родитель, закрывающий уже закрывающийся дочерний скоуп, ждёт идущий разбор
и завершается без ошибки: `CobaltDisposeError` получает только вызов, который его начал, и действует
только его `timeout`, а родитель всё равно перестаёт ждать по своему дедлайну. Вызов изнутри самого
разбора, из `AsyncDisposable.dispose` или наблюдателя, возвращается сразу и не ждёт сам себя.

`adopt` привязывает к жизни скоупа объект, не являющийся зависимостью:

```dart
scope.adopt(subscription, dispose: (it) => it.cancel());
```

---

## 11. Работа, которая обязана завершиться до старта

Две фазы, отвечают на разные вопросы.

**Фаза 0 — `@CobaltBootstrap`.** До того, как контейнер существует: платформенные биндинги, удалённый
конфиг, всё, что нужно самому графу. Шаги идут строго по порядку — сначала `order`, затем имя, чтобы
вывод был стабильным — и не могут ничего инъектировать: инъектировать пока неоткуда. Bootstrap-шаг,
чей конструктор берёт обязательные параметры, — ошибка сборки, а `cobalt_bootstrap_step_cannot_inject`
скажет об этом раньше.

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

Отработав, шаги усыновляются корневым скоупом: шаг, который что-то открыл, закрывается вместе с ним
— последним, после всего, что построено поверх. Если шаг падает, уже отработавшие освобождаются в
обратном порядке до того, как ошибка будет переброшена.

**Фаза 1 — `@CobaltInit`.** Внутри контейнера: асинхронные синглтоны в порядке зависимостей.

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

`AsyncInitializable` — интерфейс, который подразумевает аннотация. Обязателен только сам *метод*
`init()` — и парсер, и правило линтера ищут его по имени, — но объявленный интерфейс делает контракт
видимым читателю, и именно это советует каждое сообщение об отсутствующем `init()`.

Сгенерированная фабрика конструирует объект, дожидается `init()` и регистрирует его async-синглтоном
с `dependsOn`, переведённым в `CobaltKey`. Независимые инициализаторы одного уровня едут вместе через
`Future.wait`; ждёт только тот, кто действительно зависит.

Параметр конструктора сам по себе ребро порядка. Если он берет async-регистрацию того же скоупа,
генератор добавляет ее ключ в `dependsOn`, поэтому `SearchIndex` выше ждет `Database`, хотя это
нигде не написано. Зависимость из родительского скоупа ничего не требует: родитель закончил свой
`init()` до открытия дочернего. Подмена зависимости старт тоже не ломает, если она ничего не строит
асинхронно или это `.asyncSingleton`: ключ, замененный `.value`, скоуп не ждет, а `.asyncSingleton`
ждет так же, как регистрацию. `.lazyAsync` или `.asyncTransient` вместо такой зависимости роняют
старт: сгенерированный потребитель берет ее синхронным `get`.

`dependsOn`, написанный руками, это ребро порядка, а не инъекция, и он объединяется с выведенным.
Пишите его для порядка без инъекции и для трех случаев, которые генератор не трогает:

- **nullable**-параметр: `Database?` получает `null` в сборке без `Database`, и ребро там уронило бы
  старт;
- **именованная** зависимость, `@Named('main') Database`: `dependsOn` перечисляет типы, а не имена;
- зависимость, которая async **только в части** окружений класса.

Поля `@injected` для порядка тоже не читаются. Указание ключа, который зарегистрирован, но **не**
async, это ошибка сборки, а не тихий no-op, на который это похоже: ждать нечего.

`CobaltApplication.start` возвращается, когда обе фазы закончены, поэтому нет ни `allReady()`, ни
состояния «зарегистрировано, но не готово».

### Построить, когда впервые попросят

Фаза 1 строит всё на старте. Для дорогого объекта, который живёт всё приложение, но нужен немногим
экранам, пометьте его ленивым — и ничего не построится до первого `getAsync`:

```dart
@CobaltInit(lazy: true)   // или @cobaltLazyInit
class SearchEngine implements AsyncInitializable {
  SearchEngine(this._index, this._clock);

  final Model _index;     // тоже ленивый — сгенерированная фабрика его дождётся
  final Clock _clock;     // обычная регистрация, читается как всегда

  @override
  Future<void> init() async => _index.warmUp();
}
```

На члене модуля, возвращающем `Future`, то же самое — `@CobaltInject(lazyInit: true)`.

Генератор регистрирует такой класс через `registerLazyAsyncSingleton`, а его фабрика ждёт
`getAsync` для каждой зависимости, которая тоже ленивая. Три вещи — ошибки сборки, потому что каждая
иначе упала бы на устройстве:

- синхронный или eager-async класс, внедряющий ленивый, — передать ему нечего, пока никто не
  дождался; сделайте зависимого тоже ленивым или резолвьте через `getAsync` там, где он нужен;
- `@injected`-поле ленивого типа на любом классе — поля заполняются синхронно;
- `dependsOn`, указывающий на ленивую регистрацию или объявленный на ней, — `dependsOn` упорядочивает
  `init()`, а ленивую регистрацию строит не `init()`.

В рантайме она ведёт себя так, как описано в руководстве по ручному режиму: одновременные вызовы
делят одну сборку, упавшую сборку повторит следующий вызов, `get` до первого `getAsync` бросает
`CobaltLazyAsyncError`, а разбор дожидается сборки в полёте. В виджете
`CobaltAsyncBuilder<SearchEngine>` показывает `loading`, пока первый экран строит объект, и рисует
сразу на каждом следующем.


Чтобы он был готов до открытия экрана, прогрейте его: `CobaltAppScope(warmUp: [CobaltKey(SearchEngine)])`
запускает сборку сразу после подъёма графа, за приложением, а не за `loading`, а `scope.warmUp([...])`
делает то же откуда угодно. Экран, который попросит в это время, дождётся этой сборки, а не начнёт
вторую, а сбои приходят вместе как `CobaltWarmUpError`.


### Новая сборка на каждый вызов

Транзиентный класс с `@CobaltInit` строится каждым `getAsync`: каждый вызов конструирует его, ждёт
`init()` и отдаёт. Скоуп не удерживает ни один из них.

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

На члене модуля, возвращающем `Future`, то же самое — `@cobaltTransient`. Генератор регистрирует его
через `registerAsyncTransient`, а его фабрика дожидается `getAsync` для каждой ленивой зависимости.
Ошибками сборки считаются те же три вещи, что и для ленивой регистрации, — синхронный или eager
async-класс, который его инжектит, `@injected`-поле его типа и `dependsOn`, который его называет, — и
ещё две на самом классе: `lazy: true`, потому что ленивая регистрация — это один общий экземпляр, и
`dependsOn`, потому что его строит не `init()`. `dispose:` отвергается, как на любом транзиенте.

---

## 12. Значения, приходящие с места вызова

Половина объекта приходит из графа, половина — от того, кто его строит. Разметьте ту половину,
которой контейнер знать не может:

```dart
@cobaltInject
class Greeting {
  Greeting(this._config, {@cobaltParam required this.name, @cobaltParam required this.loud});

  final Config _config;
  final String name;
  final bool loud;
}
```

**Помеченный параметр всегда приходит с места вызова — даже если контейнер умеет его построить.**
`@cobaltParam Draft draft` кладёт `Draft` в запись независимо от того, зарегистрирован ли `Draft`, и
проверка полноты перестаёт его требовать. Это и значит пометка, и диагностики на «пометил то, что
граф уже умеет» нет — поэтому если значение перестало приходить, смотрите сюда раньше, чем на
регистрацию.

Генератор пишет тип аргумента рядом с контейнером как именованную запись и регистрирует
параметризованную фабрику:

```dart
// typedef GreetingArgs = ({String name, bool loud});
final greeting = context.cobaltWithParam<Greeting, GreetingArgs>((name: 'Cobalt', loud: false));
```

Прежнее имя `$GreetingArgs` еще компилируется, но помечено устаревшим и уйдет в 2.0. Если простое
имя досталось бы двум классам, генератор, как и раньше, пишет только имена с `$`.

Именованная запись, а не позиционная, даже для одного аргумента: добавление второго меняет
содержимое типа, а не его имя и не форму вызова.

Два правила, которые генератор проверяет:

- Помеченные параметры **не участвуют** ни в проверке полноты, ни в упорядочивании. `String` никто
  не регистрирует, и не должен пытаться.
- Они обязаны быть **required или нуллабельными**. У записи нет значений по умолчанию, поэтому
  `@cobaltParam this.draft = false` оставил бы вызывающего обязанным передать `draft`, а написанный
  дефолт — мёртвым. Это ошибка сборки, а не сюрприз.

Резолв такой регистрации обычным `get<T>()` бросает `CobaltParamRequiredError`; неверный тип —
`CobaltParamTypeError` с ключом и обоими типами.


### Асинхронная сборка

На `@CobaltInit`-классе сборка асинхронная. Каждый вызов конструирует экземпляр, ждёт `init()` и
отдаёт его:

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

Генератор пишет `CobaltAsyncParamFactory` и регистрирует её через `registerAsyncParamFactory`.
Экземпляр строится на каждый вызов и никогда в фазе 1, поэтому сборка отвергает `lazy: true` и
`dependsOn` на таком классе, а также `dependsOn`, который его называет; ленивые зависимости фабрика
ждёт через `getAsync`.

---

## 13. Опциональные зависимости

Вся запись — это `?` на типе; отдельной аннотации нет, потому что без `?` поле всё равно не примет
null:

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

Оба резолвятся через `getOrNull`, поэтому граф, в котором `Telemetry` не зарегистрирована, получит
null вместо падения сборки.

Нуллабельность не входит в **ключ** регистрации — `Foo?` по-прежнему читает регистрацию `Foo`, — а
опциональная зависимость остаётся ребром порядка, если её всё-таки кто-то регистрирует. `getOrNull`
отдаёт null только на «не зарегистрировано»: async-синглтон, спрошенный до `init()`, по-прежнему
бросает, потому что «не готово» и «нет вовсе» — разные факты.

**Значение по умолчанию**: второй способ сделать параметр конструктора необязательным. Если тип
никто в графе не регистрирует, генератор не передает параметр и срабатывает значение по умолчанию;
если регистрирует, параметр внедряется, как любая зависимость:

```dart
@cobaltInject
class Api {
  Api(this.client, {this.retries = 3});

  final HttpClient client;
  final int retries;
}
```

`retries` получает 3: `int` никто не регистрирует. Позиционный параметр можно опустить только с
конца: если за ним идет внедряемый, это по-прежнему ошибка сборки, и она предложит сделать параметр
именованным.

---

## 14. Типы, которые написали не вы

`@CobaltInject` вешается на класс, поэтому достаёт только до ваших классов. Для всего остального вход
— модуль: клиент из чужого пакета, значение, которое отдаёт SDK.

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

Аннотация на классе не несёт ничего: каждый член настраивает свою регистрацию теми же аннотациями,
что и класс, — время жизни, `name`, `exposeAs`, `dispose`, окружения, — а его параметры резолвятся
как параметры конструктора.

Правила, и у каждого своя причина:

- Классу нужен публичный **`const`-конструктор без аргументов** — тогда сгенерированная фабрика
  держит `const NetworkModule()` и не носит состояния.
- Возврат **`Future<T>` — единственный признак асинхронности.** Такой член становится
  async-синглтоном, а порядок между async-членами вычисляет генератор, а не вы руками.
- Члены **не могут быть абстрактными.** «Собрать класс из его же конструктора» — это то, что уже
  значит `@CobaltInject`; второго способа сказать то же самое не нужно.
- `@CobaltParam` на члене **запрещён.** Модуль регистрирует типы, которые написали не вы, а значение
  с места вызова принадлежит классу, который написали вы.

Члены участвуют во всём, в чём участвует класс: в детекте дубликатов, в топологической сортировке и
в проверке полноты.

### Обёртка вокруг регистрации

`@CobaltDecorates` оборачивает то, что отдаёт регистрация, не трогая её класс, — логирование,
повторы, кэш, метрика вокруг клиента из чужого пакета:

```dart
@CobaltDecorates(ApiClient)
class LoggingApi implements ApiClient {
  LoggingApi(this._inner, this._log);

  final ApiClient _inner;
  final Logger _log;
}
```

Сам класс не регистрируется. Генератор пишет вокруг него `CobaltDecorator` и
`scope.decorate<ApiClient>(...)` в `build()`, поэтому каждый `get<ApiClient>()`, включая
внедряемые поля, получает обёртку. В `examples/codegen_basics` такой декоратор стоит на `Repository`.

Правила, у каждого своя причина:

- Класс **реализует цель** и берёт в конструкторе **ровно один** параметр её типа — оборачиваемый
  экземпляр. Остальные параметры резолвятся из скоупа, которому принадлежит регистрация, включая
  `@Named`. `@CobaltParam` отвергается: декоратор применяет скоуп, места вызова нет.
- **Поля `@injected`** работают как на любом классе: подмешайте сгенерированный `_$ClassName`, и
  сгенерированный декоратор заполнит их сразу после конструирования, из того же резолвера. Во всех
  проверках ниже они считаются зависимостями декоратора.
- Двум декораторам одной регистрации нужен **`order:`**, меньший — внутренний. Сборка не угадывает
  и не принимает два одинаковых порядка. Декораторы, чьи окружения не пересекаются, не конкурируют.
- Цель должна быть **зарегистрирована везде, где декоратор активен**, или названа в `provides:`.
  Его зависимости проходят проверку полноты, как у любого класса, а декоратор, которому нужно
  что-то, зависящее от его собственной цели, — это цикл.
- Декоратор **не может брать ленивую async-регистрацию**: он выполняется синхронно, когда экземпляр
  отдают. Оборачивать ленивую можно.
- Async-класс, который во время фазы 1 резолвит декорированную регистрацию, **ждёт то, что резолвит
  декоратор**. Генератор дописывает это в его `dependsOn` — потребителю, а не цели, поэтому
  override цели ожидание не убирает.

В рантайме это тот же `decorate`, что в Manual Mode: удерживаемая регистрация декорируется один раз
и результат общий, override декорируется как регистрация, которую он заменил, а скоуп закрывает
внутренний экземпляр и никогда — декоратор.

`@CobaltDecorates(ApiClient, allNames: true)` оборачивает **все регистрации типа**, именованные и
нет, и превращается в `scope.decorateAll<ApiClient>(...)`. С `name:` он не сочетается, ему нужна хотя
бы одна регистрация типа везде, где он активен, и за `order:` он соревнуется с декораторами каждой
регистрации, которую оборачивает.

Декоратор регистрации корня остается в корне. Дочерний скоуп, который регистрирует тот же ключ,
затеняет ее, и то, что он отдает, не обернуто: у `@CobaltDecorates` нет `scope:`, чтобы до него
дотянуться. Уберите регистрацию из дочернего скоупа или дайте ей другое имя (для `allNames: true`
поможет только удаление); декоратор, который такой скоуп пропускает, покажет
`cobalt_decorator_misses_a_shadowing_scope`. Правило молчит, где не уверено: регистрации с
`@CobaltEnvironment`, имя, которое оно не может прочитать, два типа с одним именем.


**Хуки.** `@cobaltHookAll` на классе, наследующем `CobaltHook<T>`, добавляет его в сгенерированный
корневой скоуп — `scope.hookAll<T>(...)`, раньше всех регистраций, так что через него проходит и
eager-регистрация. Он срабатывает на каждом `T`, который строит граф, какой бы регистрацией тот ни
был построен, и подменить его не может (почему этого не может декоратор — в Manual Mode, раздел 3).
Классу нужен конструктор без обязательных параметров: хуки добавляются раньше, чем что-либо построено,
внедрять ещё нечего; то, что ему нужно, он резолвит из `resolver`, который получает `onBuilt`.
Несколько хуков добавляются по `order:`, затем по имени класса; `@CobaltEnvironment` ограничивает хук
как любую регистрацию.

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

## 15. Один граф, несколько сборок

Пропустите это, пока одной сборке действительно не понадобится другая реализация, чем другой.
Проект, никогда не пишущий `@CobaltEnvironment`, имеет один граф, все регистрации принадлежат ему, а
`startCobalt()` не берёт аргументов вовсе.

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

Аннотация повторяется, а не принимает список: регистрация принадлежит *множеству* окружений, а старт
выбирает ровно *одно*. `dev`, `stage`, `prod` и `test` — константы, а не закрытое множество:
`@CobaltEnvironment('canary')` ведёт себя точно так же.

Сгенерированный контейнер принимает выбор полем и оборачивает `if` только ограниченные регистрации —
ровно то, что вы написали бы руками:

```dart
if (environment.matches(const <String>{'dev', 'test'})) {
  scope.registerLazySingleton<ApiClient>(const _FakeApiClientFactory());
}
```

Отсюда три следствия:

- **Это остаётся опциональным до конца.** Параметр появляется, только когда что-то называет
  окружение, и даже тогда у него дефолт `CobaltEnvironment.defaultEnvironment` — то единственное
  окружение, в котором живёт неразделённый граф. Этот дефолт матчит только неограниченные
  регистрации, поэтому старт разделённого графа без выбора оставляет разделённые типы
  незарегистрированными, и первый же резолв падает, сообщая об этом, а не отдаёт молча не тот класс.
- **Ничто не регистрируется дважды.** Две регистрации одного ключа с пересекающимися окружениями —
  ошибка сборки, называющая обе; сюда входит и случай, когда одна не называет окружения вовсе, ведь
  неограниченная регистрация присутствует везде.
- **Полнота проверяется по каждому окружению отдельно**, поэтому `dev`-регистрация не удовлетворит
  зависимого, который работает и в `prod`.

Bootstrap-шаги тоже принимают окружения. Когда хоть один это делает, `cobaltBootstrapSteps` становится
функцией выбранного окружения, а пропущенные шаги не запускаются и не усыновляются.

Дочерний скоуп наследует окружение. Сгенерированный root записывает в свой скоуп то, с которым его
построили, `scope.environment`, и сгенерированный builder дочернего скоупа, которому окружение не
передали, берет его оттуда: `SessionScope(user)` под root, запущенным для `prod`, регистрирует
`prod`-классы сессии. `SessionScope(user, environment: CobaltEnvironment.dev)` заменяет его для этого
скоупа и скоупов ниже. Builder, написанный руками, читает `scope.environment` так же.

`cobalt_environment_needs_a_registration` ловит случай, когда `@CobaltEnvironment` стоит на классе,
который никто не регистрирует, — там она молча ничего не делает.

---

## 16. Плагин линтера

Двадцать три правила на том же слое разбора, которым пользуется генератор, — ошибка видна в редакторе,
а не только когда отработает `build_runner`.

```yaml
# analysis_options.yaml
plugins:
  cobalt_lint: ^1.0.0
```

| Правило | Что ловит |
|---|---|
| `cobalt_missing_injection_mixin` | `@injected`-поля без `with _$ClassName` на классе, который контейнер регистрирует или применяет как декоратор |
| `cobalt_injected_field_needs_an_injectable` | `@injected`-поля на классе, который контейнер не регистрирует и не применяет как декоратор |
| `cobalt_param_needs_an_injectable` | `@CobaltParam` на классе, который контейнер не регистрирует вовсе |
| `cobalt_injected_field_must_be_late_final` | `@injected` на изменяемом, не-late или статическом поле |
| `cobalt_injectable_must_be_constructible` | `@CobaltInject` на абстрактном классе или классе без публичного генеративного конструктора |
| `cobalt_init_requires_init_method` | `@CobaltInit` на классе без `init()` |
| `cobalt_bootstrap_requires_run_method` | `@CobaltBootstrap` на классе без `run()` |
| `cobalt_bootstrap_step_cannot_inject` | bootstrap-шаг, чей конструктор берёт обязательные параметры |
| `cobalt_environment_needs_a_registration` | `@CobaltEnvironment` на классе, который никто не регистрирует |
| `cobalt_dependency_is_not_registered` | инъектируемая зависимость, которую ничто в пакете не регистрирует, либо цель или зависимость декоратора, которую никто не регистрирует, или зависимость, которую регистрирует только дочерний скоуп, невидимый классу |
| `cobalt_dependency_cycle` | инъектируемый класс, который в итоге зависит от самого себя, в том числе через свой декоратор |
| `cobalt_registration_is_never_released` | зарегистрированный класс с `dispose()` или `close()`, которых скоуп не видит |
| `cobalt_resource_is_never_closed` | Регистрация держит то, что надо закрывать, и не предлагает способа закрыть |
| `cobalt_lazy_registration_injected_synchronously` | ленивая async-регистрация внедрена туда, где её некому ждать, — в синхронный или eager-конструктор, в `@injected`-поле или в декоратор |
| `cobalt_async_transient_read_synchronously` | `get`, `getOrNull`, `getAll` или `context.cobalt` на async-транзиенте — это исключение всегда; нужен `getAsync` |
| `cobalt_read_does_not_match_registration` | чтение, которое падает всегда: `get`, `getAsync` или `context.cobalt` у регистрации со значением с места вызова, `getWithParam` у той, что строится из него асинхронно, или `getWithParam` у регистрации без значения |
| `cobalt_depends_on_lazy_registration` | `@CobaltInit(dependsOn: [...])` с ленивой async-регистрацией, которую `init()` никогда не строит |
| `cobalt_override_needs_type_argument` | `CobaltOverride` или `CobaltParamOverride` без аргумента типа — ключ, который он подменяет, выводит Dart |
| `cobalt_decorator_misses_a_shadowing_scope` | декоратор регистрации корня, ключ которой регистрирует и дочерний скоуп, так что дочерний отдает ее без обертки |
| `cobalt_marker_value_needs_a_name` | значение маркера `@CobaltChildScope` типа `String`, `int`, `double`, `num` или `bool` без `@Named` |
| `cobalt_hook_added_too_late` | `hookAll` после eager-регистрации или `get` на том же скоупе — в одном каскаде или раньше в блоке, — который скоуп отвергает с `CobaltHookError`; добавляйте хуки до того, как что-то построено |
| `cobalt_registration_is_not_generated` | зарегистрированный класс, которого еще нет в `lib/cobalt.g.dart`, аннотированный после последней сборки: запустите `build_runner` |
| `cobalt_bloc_provider_closes_a_scoped_bloc` | `BlocProvider(create:)`, который отдает bloc из скоупа и закрывает его, пока скоуп его держит: нужен `BlocProvider.value` |

Семь правил предлагают в IDE быструю правку: она сама допишет недостающие `late final`, миксин,
`@cobaltInject`, `lazy: true` или `implements Disposable`. Какое правило что
исправляет, перечислено в [README пакета](packages/cobalt_lint/README.md#quick-fixes).

Две вещи про подключение стоят реального времени:

1. Секция `plugins:` **работает только в корне пакета или workspace**. Во вложенном
   `analysis_options.yaml` она молча игнорируется — ни ошибки, ни диагностик. По той же причине
   `dart analyze <вложенный/каталог>` её не применяет; анализируйте корень workspace.
2. Сервер анализа кэширует сборку плагина на контекст. «Правило не срабатывает» чаще означает
   устаревшую сборку, чем неверное правило: тронь файл плагина или перезапусти сервер.

Последние два правила отвечают на те же вопросы, что и генератор, только раньше и без полной сборки.
Они сознательно тише генератора: читают синтаксический индекс пакета, поэтому там, где индекс не
может быть уверен, они молчат, а не сообщают о том, что на самом деле в порядке. Авторитет — сборка;
редактор — быстрый путь.

---

## 17. Наблюдение за графом

Наблюдатели видят появление скоупов, построение инстансов, завершение старта, падение разбора.
Передавайте их туда, где создаётся граф; каждый скоуп, поднятый ниже, их наследует.

`startCobalt()` наблюдателей не принимает — это короткий путь. Как только они понадобились,
идите через билдер, который вы и так композируете:

```dart
final scope = await CobaltApplication.start(
  root: const NotesScope(notesEnvironment),
  bootstrap: cobaltBootstrapSteps(notesEnvironment),
  rootName: cobaltRootScopeName,
  observers: [CobaltLogObserver(const CobaltDeveloperLogSink())],
);
```

Во Flutter-приложении это параметр `observers:` у `CobaltAppScope.builder`.

В колбэки приходят `CobaltScopeRef` и `CobaltKey` — описатели, а не живые объекты, — и исключение из
колбэка проглатывается: наблюдение не должно ломать наблюдаемое. Резолв не логируется: попадание в
кэш — горячий путь, а видеть стоит **построение** инстанса. Каждая сборка засекается: за
`onInstanceCreated` следует `onInstanceBuilt` с её длительностью — всё время от вызова фабрики, включая
вложенные сборки и каждый `await`, — и наблюдатели журнала пишут её в ту же строку.

Перед ним `onInstanceSelfTime` сообщает, сколько из этого сборка потратила на себя, без сборок, которых
она ждала; запись журнала несет это как `selfTook`. Именно это число находит медленное: полное время
класса, который резолвит медленную зависимость, почти целиком время зависимости.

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

### На что ушел старт

`CobaltStartupObserver` собирает шаги bootstrap и то, что старт строит в корневом скоупе (eager- и
async-синглтоны), и сводит это в отчет, когда старт вернулся:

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

Сборку, которая в основном ждет, ускорять бесполезно: смотрите, чего она ждет. Ленивый синглтон,
который экран строит позже, в старт не входит. Во Flutter передайте наблюдателя в `observers:`
`CobaltAppScope` и прочитайте `report`, когда покажется первый экран.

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

## 18. Тесты

Первое, что надо знать, — это ловушка, а не API. `testWidgets` выполняет своё тело в fake-async
зоне, где `Future.delayed` в инициализаторе не завершается никогда. **Стройте граф в `setUp`**, а
утверждения обо всём графе держите в обычном `test`.

```dart
late CobaltScope scope;

setUp(() async {
  scope = await cobaltTestScope(root: const CobaltRoot());
});
```

Сгенерированный билдер идёт туда напрямую — ровно так же, как им пользуется приложение.
`cobaltTestScope` и `cobaltTestRoot` разбираются вместе с тестом: это как раз та часть, которую легко
забыть, а забытая она не падает, а протекает в следующий тест.

### Подмена

Отдайте замену сгенерированной функции старта или тестовому хелперу, который её вызывает. Она
попадает в корень, где зарегистрировано всё сгенерированное, а сгенерированная регистрация того же
ключа пропускается, а не падает как дубликат:

```dart
final scope = await cobaltTestScope(
  root: const CobaltRoot(),
  overrides: [CobaltOverride<ApiClient>.value(FakeApiClient())],
);
```

Тот же список принимает `startCobalt(overrides: [...])`, а `CobaltAppScope(overrides: () => [...])` —
функцию, которую вызывает на каждом старте, чтобы рестарт не получил значение, уже закрытое прошлым
графом; в приложении это флейвор или debug-меню. `.value` принимает готовый объект, `.lazy` и `.transient` —
фабрику, `.asyncSingleton`, `.lazyAsync` и `.asyncTransient` — асинхронную фабрику,
`CobaltParamOverride<T, P>` — параметризованную. Eager-синглтон эмитится как
`registerEagerSingleton`, поэтому подменённый не строится вовсе.

Подмена никогда не бывает тихой: наблюдатели получают `onRegistrationOverridden`, а
`overriddenKeys` перечисляет подменённое. Указывайте аргумент типа — внутри списка Dart выводит его
как `Object`, и скоуп отвергает такой override сразу при создании.

`.asyncSingleton` строится во время `init()` и принимает `dependsOn` и `dispose`, поэтому дублер
класса с `@CobaltInit` по-прежнему ждет то, что ему нужно. `.lazyAsync` строится только первым
`getAsync`, а `.asyncTransient` — каждым: вместо зависимости, которую потребитель берет синхронным
`get`, они роняют старт — там нужны `.value` или `.asyncSingleton`.

`CobaltScopeWidget`, scoped-виджеты и каждый маршрут, владеющий флоу, тоже принимают `overrides` —
функцией, которая вызывается при каждом создании их скоупа. Так в виджет-тесте монтируют один экран
с двойником на месте. Они подменяют то, что регистрирует этот скоуп; ключ, которым владеет предок,
подменяется у предка, а попытка сделать это в дочернем скоупе падает с именем владельца.

Затенение из дочернего скоупа по-прежнему работает и достаёт только до того, что резолвится из
дочернего скоупа:

```dart
final overrides = scope.pushForTest()
  ..registerSingleton<ApiClient>(FakeApiClient());
```

**Фабрика выполняется на скоупе, которому принадлежит её собственная регистрация**, а всё
сгенерированное живёт в корне, поэтому каждый сгенерированный потребитель получает настоящий
`ApiClient`. `ownerOf<T>()` говорит об этом раньше, чем тест:

```dart
expect(scope.ownerOf<Repository>(), same(scope.root));
```

Сгенерированный дочерний скоуп в тесте открывается так же, как в приложении, через `openForTest`
из `cobalt_test`, и разбирается, когда тест заканчивается:

```dart
final session = await app.openForTest(
  SessionScope(user),
  overrides: [CobaltOverride<SessionActivityLog>.value(FakeActivityLog())],
);
```

Подмены заменяют то, что регистрирует `SessionScope`, поэтому их видит каждый потребитель внутри
сессии.

### Что всё ещё требует проверки в рантайме

Проверка полноты покрывает сгенерированный контейнер. Две вещи лежат вне неё и стоят теста:

```dart
await expectGraphResolves(scope);
```

Первая — всё, что вы пообещали через `provides:`: проверка вам поверила. Вторая — любая рукописная
регистрация, которую вы вкомпоновали ([§6](#6-композиция-поверх-сгенерированного-корня)).

Он терминален: резолв **и есть** проверка, поэтому после него каждый ленивый синглтон построен, а
порядок разбора другой. Держите его в отдельном тесте. Параметризованная регистрация попадает в
отчёт поимённо как `unchecked`, а не пропускается молча, — дайте ей образец, чтобы покрыть:

```dart
await expectGraphResolves(scope, params: {CobaltKey(Greeting): (name: 'x', loud: false)});
```

### Форма графа

Полноту графа держит генератор; снимок показывает изменение его формы — `@cobaltTransient`, ставший
ленивым синглтоном, читается как одна изменённая строка. `describeGraph` выводит регистрации каждого
скоупа — вид, подмены, декораторы, — ничего не строя, а `expectGraphSnapshot` сравнивает это с файлом
рядом с тестами:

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

### Фикстуры

```dart
final scope = cobaltTestRoot()
  ..registerLazySingleton<Clock>(FnFactory((_) => FixedClock(DateTime(2026))))
  ..registerSingleton<Config>(const Config())
  ..registerAsyncSingleton<Db>(AsyncFnFactory((_) async => Db()));

await scope.init();
```

Они избавляют от класса-фабрики на каждую заглушку в тестах, которым не нужен весь сгенерированный
граф. Async-регистрации обязаны существовать **до** `init()` — поэтому фикстуры кладутся в свежий
корень, а не в уже запущенный скоуп.

`DisposeRecorder` — фикстура для утверждений о разборе, с журналом на инстанс, а не общим: скоуп,
разобравшийся после своего теста, не сможет отчитаться в следующий. `CapturingObserver` собирает
события для утверждений о том, что граф делал.

### Виджет-тесты

`cobalt_test_flutter` несёт два хелпера, у которых очевидное написание — неверное:

```dart
await settle(tester);                    // не pumpAndSettle: он крутится вечно на индикаторе загрузки
final scope = mountedRootScope(tester);  // граф приложения, из-под билдера MaterialApp
```

### Как держать сгенерированный код честным в CI

Перегенерировать и упасть на диффе:

```bash
dart run build_runner build
git diff --exit-code
```

Без этого вывод генератора расходится с аннотациями, и никто не замечает, пока граф не окажется
неверным в рантайме.

---

## 19. Ошибки, о которых стоит знать заранее

Каждая найдена дорого — в этом репозитории или в приложениях, ради которых он писался.

- **Не закоммитить `cobalt.g.dart` или закоммитить устаревший.** Перегенерируйте в CI и сверяйте
  диффом. Это единственная реальная обязанность по обслуживанию в этом режиме.
- **Два `@CobaltScopeRoot` в одном пакете.** Ошибка сборки, и лечится она двумя пакетами:
  `cobalt_container` агрегирует весь пакет в один корень.
- **`@CobaltInject` на generic-классе без `instantiations`.** Отвергается: генератору никто не
  говорит, какие инстанциации регистрировать. Перечислите их, как в
  `@CobaltInject(instantiations: [Cache<Note>, Cache<User>])`, выписав каждый аргумент типа, или
  разметьте конкретный подтип. Рядом с `instantiations` `exposeAs` пишется без аргументов типа.
  Дженерики прекрасно работают как зависимости и как цели `exposeAs`.
- **`@injected` без `with _$ClassName`.** Поля остаются незаполненными, и первое же чтение даёт
  `LateError`. Линтер скажет раньше.
- **Пообещать через `provides:` и не зарегистрировать.** Проверка вам поверила, поэтому отказ уехал
  в рантайм. Покрывайте `expectGraphResolves`.
- **Построение графа внутри `testWidgets`.** Fake-async, ничего не завершается, таймаут, которому
  нечего предъявить. `setUp`.
- **Подмена ниже потребителя.** Фабрика выполняется на скоупе-владельце. `ownerOf<T>()` скажет об
  этом раньше, чем ассерт.
- **`BlocProvider(create:)` для блока, которым владеет скоуп.** Два владельца, и виджет успевает
  первым. `BlocProvider.value`.
- **`ChangeNotifier` или `Cubit`, зарегистрированный без объявления закрываемости.** Построен,
  использован, никогда не закрыт, молча. `implements Disposable`, `with CobaltBloc` или `dispose:`.
- **Старый `dart` первым в PATH.** Ломается негромко и не там: `dart analyze` выдаёт фантомные issue
  против чужого анализатора, а вывод генератора смещается между версиями форматтера. Проверяйте
  `dart --version`, прежде чем верить прогону.

---

## Куда дальше

- [GUIDE_MANUAL.ru.md](GUIDE_MANUAL.ru.md) — тот же рантайм без шага сборки и что с чем
  композируется.
- [docs/OVERVIEW.ru.md](docs/OVERVIEW.ru.md) — что такое Cobalt и почему каждое решение принято именно так.
- [MIGRATION.ru.md](MIGRATION.ru.md) — с `get_it` и `injectable`, включая то, что не переводится.
- `examples/codegen_basics` — наименьшая генерируемая обвязка, `examples/notes_app` — наибольшая.
  Оба запускаются из галереи: `cd examples/gallery && flutter run`.
