<p align="center">
  <a href="MIGRATION.md">English</a> · <a href="MIGRATION.ru.md">Русский</a> · <a href="MIGRATION.zh-CN.md">中文</a> · <a href="MIGRATION.ko.md">한국어</a>
</p>

> Перевод [MIGRATION.md](MIGRATION.md). Канонический текст — английский: при расхождении верен он.

# Миграция на Cobalt

Никто не начинает Flutter-приложение без DI, чтобы потом пойти выбирать фреймворк. Вы здесь потому,
что у вас уже есть `get_it` — или `get_it` + `injectable` — и что-то в нём перестало масштабироваться.

Гайд состоит из двух половин: что во что переводится и что не переводится вовсе. Полезна вторая.

Уже на Cobalt 1.x? Раздел [С 1.x на 2.0](#с-1x-на-20) перечисляет, что поправить до 2.0. На 0.x
это делает раздел [С Cobalt 0.x на 1.0](#с-cobalt-0x-на-10) в конце.

## Единственное правило, с которым миграция переживаема

**Двигайтесь от листьев внутрь.** Сначала регистрируйте то, от чего не зависит ничто; дайте Cobalt и
старому контейнеру сосуществовать; и переводите корень только тогда, когда всё под ним уже принадлежит
Cobalt.

Manual Mode существует ровно для этого. Сгенерированный контейнер и рукописный — один и тот же
рантайм, поэтому наполовину смигрированное приложение это нормальное состояние, а не сломанное:

```dart
final app = await CobaltApplication.start(root: const AppScope());

// Всё, что ещё не переехало, по-прежнему приходит из get_it. Одна строка, удаляется последней.
GetIt.I.registerSingleton<Database>(app.get<Database>());
```

Не поддавайтесь искушению перевести корневой компонент первым. У него больше всего рёбер, и пока его
зависимости не принадлежат Cobalt, вы не выигрываете ничего.

## get_it → Cobalt

### Регистрация

| get_it | Cobalt |
|---|---|
| `registerFactory<T>(() => T())` | `registerTransient<T>(const TFactory())` |
| `registerSingleton<T>(instance)` | `registerSingleton<T>(instance)` |
| `registerLazySingleton<T>(() => T())` | `registerLazySingleton<T>(const TFactory())` |
| `registerSingletonAsync<T>(() async => …)` | `registerAsyncSingleton<T>(const TFactory())` |
| `registerSingletonWithDependencies<T>(…, dependsOn: [A])` | `registerAsyncSingleton<T>(…, dependsOn: {CobaltKey(A)})` |
| `registerLazySingletonAsync<T>(() async => …)` | `registerLazyAsyncSingleton<T>(const TFactory())` |
| `registerFactoryAsync<T>(() async => …)` | `registerAsyncTransient<T>(const TFactory())`, читается через `getAsync` |
| `registerFactoryParam<T, P, void>((p, _) => …)` | `registerParamFactory<T, P>(const TFactory())` |
| `registerFactoryParamAsync<T, P, void>((p, _) async => …)` | `registerAsyncParamFactory<T, P>(const TFactory())`, read with `getAsyncWithParam` |
| `getIt<T>()` / `getIt.get<T>()` | `scope.get<T>()` |
| `getIt<T>(instanceName: 'a')` | `scope.get<T>(name: 'a')` |
| `await getIt.getAsync<T>()` | `await scope.getAsync<T>()` |
| `getIt.isRegistered<T>()` | `scope.isRegistered<T>()` |
| `pushNewScope(...)` | `scope.push('name')` |
| `popScope()` | `await child.dispose()` |
| `reset()` | `await root.dispose()` |
| `allowReassignment = true` или `unregister<T>()`, затем регистрация фейка | `overrides: [CobaltOverride<T>.value(fake)]` у `start`, `CobaltScope.root` или тестовых хелперов |

Видимое отличие — **объект-фабрика вместо замыкания**. Это покупает две вещи: регистрация может быть
`const`, а граф становится инспектируемым значением вместо захваченного состояния — именно это
позволяет генератору его эмитить, а линтеру читать.

### Жизненный цикл

У `allReady()` и `isReady<T>()` нет аналога, и он не нужен. `CobaltApplication.start` возвращается
только когда весь асинхронный граф поднят, так что опрашивать нечего и таймаут подбирать не надо:

```dart
// get_it
GetIt.I.registerSingletonAsync<Database>(() => Database.open());
await GetIt.I.allReady(timeout: const Duration(seconds: 30));

// Cobalt
final app = await CobaltApplication.start(root: const AppScope());
```

У `signalReady` и режима ручной сигнализации аналога тоже нет. Cobalt выводит готовность из графа, а не
из вашего объявления о ней.

### Скоупы — дерево, а не стек

Это то изменение, которое действительно важно, и то, на котором механический перенос ошибается.

Скоупы get_it — **плоский LIFO-стек**: `pushNewScope` всегда кладёт в один и тот же стек, а `get<T>()`
идёт по нему сверху вниз. Два независимых поддерева — скажем, две вкладки со своими сессиями —
невыразимы.

Скоупы Cobalt образуют **дерево**. `push` создаёт ребёнка *этого* скоупа, а резолв поднимается к корню
через родителей. То есть:

```dart
final tabA = app.push('tab:a');
final tabB = app.push('tab:b');   // сосед, а не «сверху на tabA»
```

Практические следствия при переносе:

- Пара `pushNewScope`/`popScope`, которая на деле означала «временная подмена», переносится напрямую.
  Та, что полагалась на порядок в стеке между несвязанными фичами, скорее всего прятала баг, который
  дерево делает невозможным.
- Разбор идёт LIFO **по порядку создания**, а не по порядку объявления. Если ваш старый teardown зависел
  от порядка объявления полей, он уже был хрупким.
- Кто скоуп создал, тот его и разбирает. Никакого «текущего скоупа» в воздухе нет.

### Чего у Cobalt нет

Знайте это до того, как решитесь переезжать:

- **`registerFactoryParam<T, P1, P2>`** — у Cobalt `registerParamFactory<T, P>` берёт один параметр,
  и несколько превращаются в одну запись (record). Берите **именованную** форму,
  `({int id, String title})`: она сохраняет имена и на месте вызова, и в фабрике, чего позиционная
  не делает. В запись едут только значения, которых контейнер знать не может, — зависимости
  по-прежнему приходят из резолвера, поэтому запись обычно короче списка параметров, который она
  заменяет. В Code-Gen Mode всё это писать не нужно: пометьте параметры `@CobaltParam`, и генератор
  сам напишет тип записи, фабрику и регистрацию.
- **`resetLazySingletons`** — вместо этого разберите скоуп. Сброс инстансов под живыми держателями это
  ровно тот класс багов, ради предотвращения которого скоупы и существуют.
- **Глобальный инстанс.** Никакого `GetIt.I` нет. Скоуп передают, инжектят или читают из дерева виджетов
  через `context.cobalt<T>()`. Это осознанно: именно глобал делает графы get_it непригодными для
  параллельного тестирования.
- **Мок резолвера.** `CobaltResolver` — `base`-класс, его нельзя ни реализовать,
  ни замокать: именно это позволяет ему расти в минорных релизах. Там, где тест
  мокал `GetIt`, постройте настоящий скоуп через `cobaltTestRoot()` из
  `cobalt_test` и зарегистрируйте в нём дублёров или передайте графу override.

## injectable → Cobalt

### Аннотации

| injectable | Cobalt |
|---|---|
| `@injectable` | `@cobaltTransient` — свежий инстанс на каждый резолв |
| `@singleton` | `@cobaltSingleton` — eager, строится при сборке контейнера |
| `@lazySingleton` | `@cobaltInject` — дефолт, и чаще всего именно он вам и нужен |
| `@Injectable(as: Foo)` | `@CobaltInject(exposeAs: Foo)` |
| `@Named('a')` | `@Named('a')` |
| `@Environment(Environment.dev)` | `@CobaltEnvironment.dev` — повторите аннотацию для нескольких |
| `@preResolve` | `@CobaltInit()` |
| `@disposeMethod` | `implements Disposable` / `AsyncDisposable` |
| `@factoryMethod` | первый публичный генеративный конструктор, а если нужен не он — член `@CobaltModule` |
| `@factoryParam` | `@CobaltParam` на параметре конструктора |
| `@InjectableInit()` + `configureDependencies()` | `@CobaltScopeRoot()` + сгенерированный `startCobalt()` |

### Что меняет форму

**`@module` становится `@CobaltModule` и остаётся почти таким же.** Форма переносится без изменений —
класс, чьи члены отдают типы, которые вы не писали:

```dart
// injectable
@module
abstract class AppModule {
  @lazySingleton
  Dio get dio => Dio();
}

// Cobalt
@cobaltModule
class AppModule {
  const AppModule();

  @cobaltInject
  Dio get dio => Dio();
}
```

Три отличия. Класс **конкретный, с `const` конструктором**, а не абстрактный: Cobalt зовёт член на
`const AppModule()`, а не генерирует подкласс. **Абстрактные члены отвергаются** — у injectable они
значат «собери из собственного конструктора», а это ровно то, что уже значит `@CobaltInject` на
классе, привязка же к интерфейсу — это `exposeAs`. И асинхронность помечается одним лишь
`Future<T>`: `@preResolve` не нужен.

**`dispose:` заменяет `@disposeMethod` для чужих типов.** Свой класс реализует `Disposable`, а `Dio`
не может, поэтому способ закрытия называет регистрация: `@CobaltInject(dispose: closeClient)`.

**`@Order` исчезает.** injectable заставляет объявлять порядок; Cobalt его вычисляет. Регистрации
сортируются компайл-тайм топологической сортировкой, где поля с property injection считаются рёбрами
графа, а цикл валит сборку, называя цикл, а не рекурсирует до переполнения стека.

**Дженерик-классы называют свои инстанциации.** Голый `@CobaltInject class Cache<T>` дает ошибку
сборки, потому что ничто не сообщает генератору, какие инстанциации регистрировать. Перечислите их, и
каждая станет отдельной регистрацией со своим `Store<Note>` или `Store<User>`:

```dart
@CobaltInject(instantiations: [Cache<Note>, Cache<User>])
class Cache<T> {
  Cache(this.store);
  final Store<T> store;
}
```

Каждый аргумент типа выписывается явно, а `exposeAs` без них: `exposeAs: Store` выставляет
каждую инстанциацию под своим `Store<Note>`. Поля
`@injected` работают, миксин принимает параметры типа: `class Cache<T> with _$Cache<T>`. Дженерик-*зависимости* работают нормально: `Repository<User>` и `Repository<Order>` это
разные регистрации.

### Что вы получаете

**Property injection** — то, ради чего стоит переезжать, если у ваших контроллеров от пяти до
четырнадцати аргументов конструктора:

```dart
// было
class NotesCubit extends Cubit<NotesState> {
  NotesCubit({
    required this.repository,
    required this.telemetry,
    required this.session,
    required this.formatter,
    required this.config,
  }) : super(const NotesState());
  …
}

// стало
@cobaltTransient
class NotesCubit extends Cubit<NotesState> with _$NotesCubit {
  NotesCubit() : super(const NotesState());

  @injected
  late final NoteStore _repository;

  @injected
  late final Telemetry _telemetry;
}
```

Миксин генерируется рядом с классом и заполняет поля сразу после конструктора. Поля могут быть
приватными — part-файл лежит в той же библиотеке. `late final` обязателен, поэтому повторное
присваивание бросит исключение, а не подменит зависимость молча.

**Настоящий разбор.** Скоуп владеет тем, что создал, и разбирает это в обратном порядке создания.
Выход из аккаунта становится `await sessionScope.dispose()` — ни одного слушателя сессии и ни одного
`reset()`, прибитого к доменным интерфейсам.

## flutter_bloc и provider → Cobalt

Ни то ни другое не заменяется целиком, и пути у них разные.

**`provider` — это то, чем `CobaltScopeProvider` уже является.** Если он у вас только для того, чтобы
пробросить контейнер вниз по дереву — а рукописный DI делает именно это, — такое применение
исчезает: `CobaltAppScope` публикует корень, а `context.cobalt<T>()` его читает. Если
`ChangeNotifierProvider` даёт поддереву объект со временем жизни — это `CobaltScopeWidget`, и время
жизни становится скоуповым, а не ручной бухгалтерией виджета.

**`flutter_bloc` не заменяется вовсе.** Блок строит Cobalt, рисует его по-прежнему `BlocBuilder`.
Резолвите там, где раньше создавали:

```dart
BlocProvider.value(
  value: context.cobalt<CounterCubit>(),
  child: const CounterView(),
)
```

Вслух стоит сказать про разбор. Скоуп освобождает то, что реализует `Disposable` или
`AsyncDisposable`, а `Cubit` закрывается через `Future<void> close()` — это не то и не другое.
Мостик пишется один раз на класс:

```dart
class CounterCubit extends Cubit<int> with CobaltBloc {}
```

Этот миксин — [`cobalt_bloc`](https://pub.dev/packages/cobalt_bloc), пакет существует ради одной этой
фразы; написать `implements AsyncDisposable` и `Future<void> dispose() => close();` руками — то же
самое. Для блока, в который не примешаться, называется функция:
`@CobaltInject(dispose: closeBloc)`. И провайдить через `BlocProvider.value`, а не
`BlocProvider(create: ...)`: второй закрывает то, что ему передали, а владеет этим скоуп.

`ChangeNotifier` требует ещё меньше: его `dispose` уже совпадает по сигнатуре, так что
`implements Disposable` — вся правка. Пропустите любое из двух — и объект построится, поработает и
не закроется никогда, молча. Полная таблица — в
[README `cobalt_flutter`](packages/cobalt_flutter/README.md).

## Разобранный порядок действий

1. Добавьте `cobalt`, он реэкспортирует аннотации; старый контейнер оставьте на месте.
2. Напишите корневой `CobaltScopeBuilder` с двумя-тремя листовыми сервисами, от которых не зависит ничто.
   Стартуйте его в `main` рядом со старым контейнером.
3. Мост: зарегистрируйте эти инстансы в старом контейнере, чтобы существующие места вызова продолжали
   работать.
4. Переводите потребителей этих листьев. Каждый переведённый убирает строку из моста.
5. Повторяйте, двигаясь внутрь. Мост монотонно сокращается — если он перестал сокращаться, оставшиеся
   рёбра что-то говорят вам о дизайне.
6. Когда мост опустеет, удалите старый контейнер и переведите приложение на `CobaltAppScope`.
7. Только теперь думайте о кодогенерации: добавьте `cobalt_generator` и заменяйте рукописные регистрации
   аннотациями по одному файлу за раз.

Шаг 7 намеренно последний. Генерация — это удобство поверх рантайма, которому вы уже должны доверять.

## Внутри 1.x: имена 1.10

В 1.10 несколько членов переименованы; ничего не перестаёт компилироваться, старые имена уйдут в
2.0:

- `registerFactory` → `registerTransient`, `registerAsyncFactory` → `registerAsyncTransient`;
- `debugResolve`, `debugResolveAsync`, `debugResolveWithParamAsync` → `resolveKey`,
  `resolveKeyAsync`, `resolveKeyWithParamAsync`; `debugResolveWithParam` →
  `await resolveKeyWithParamAsync(...)`, руками;
- `cobaltShellRoute(...)` → `CobaltShellRoute(...)`.

`dart fix --apply` выполняет эти переименования, кроме `debugResolveWithParam`.

Обновляйте `cobalt_generator` вместе с `cobalt`. Генератор 1.9 рядом с ядром 1.10 по-прежнему пишет
в `cobalt.g.dart` `registerFactory` и `registerAsyncFactory`, а `dart analyze` сообщает об этом как
о `deprecated_member_use`, и с `--fatal-infos` падает. Поднимите генератор до 1.10 и снова запустите
`dart run build_runner build`.

## С 1.x на 2.0

**2.0 ещё не вышла.** Раздел написан заранее, чтобы работу можно было сделать на 1.x, где всё ещё
компилируется. До выхода 2.0 он может измениться.

2.0 удаляет то, что 1.x пометила устаревшим. Кроме этого, в 2.0 планируется поднять нижнюю границу
до Dart 3.13 / Flutter 3.47, сменить тип четырёх ошибок и перевести `CobaltInspectorThemeData.of`
на тему `material_ui`. Большую часть перехода можно сделать на 1.10, по одной пометке за раз, и тогда шаг на 2.0 сводится в
основном к смене версии. Переименования самой 1.10 — в разделе
[Внутри 1.x: имена 1.10](#внутри-1x-имена-110) выше.

### Шаги

1. Поднимите все пакеты `cobalt*` до последней 1.10.x, все вместе, и перегенерируйте:
   `dart run build_runner build`. Генератор 1.10 больше не пишет устаревшие вызовы в
   `cobalt.g.dart`.
2. Запустите `dart fix --apply`. Затем каждое `deprecated_member_use`, которое `dart analyze` всё ещё
   показывает для имени Cobalt, исправьте руками по таблице ниже.
3. Проверьте каждый `catch` вокруг вызовов Cobalt, как сказано в разделе [Ошибки](#ошибки) ниже.
4. Для 2.0 во всех пятнадцати пакетах планируется Dart 3.13 / Flutter 3.47 или новее. Обновляйтесь,
   только когда переходите на 2.0.
5. Поднимите все ограничения `cobalt*` до `^2.0.0` одним коммитом: `dependencies`,
   `dev_dependencies` и `plugins: cobalt_lint:` в `analysis_options.yaml`.
6. Перегенерируйте, прогоните тесты и сравните снимки графа. Прочитайте diff снимка, прежде чем
   переписать его с `COBALT_UPDATE_SNAPSHOTS=1`.

Если обновить Dart или Flutter нельзя, оставайтесь на 1.x. После выхода 2.0.0 линия `1.x` шесть месяцев
получает исправления серьёзных ошибок, без новых функций.

### Что удаляет 2.0

Столбец «Fix» говорит, делает ли замену `dart fix --apply`.

| Устарело с | Имя | Вместо него | Fix |
|---|---|---|---|
| 1.2 | `debugKindOf(key)` | `registrationOf(key)?.kind` | руками |
| 1.2 | `debugDecoratorsOf(key)` | `registrationOf(key)?.decorators` | руками |
| 1.2 | `CobaltScope.debugRegistrationsOf(builder)` | `CobaltScope.previewRegistrations(builder)`, список `CobaltRegistrationInfo`, а не map | руками |
| 1.2 | `debugImplementationOf(key)` | `registrationOf(key)?.implementation` | руками |
| 1.2 | `debugAdopted` | `adoptedTypes`, список `Type`, а не строк | руками |
| 1.2 | `debugHooks` | `hooks`, список `CobaltHookInfo`, а не строк | руками |
| 1.2 | `debugDescribeTree()` | `describeTree()` | да |
| 1.6 | `CobaltScopedStatefulWidget`, `CobaltScopedState` | `CobaltScopeWidget` вокруг `StatefulWidget`, ниже | руками |
| 1.7 | сгенерированные `$CobaltRootScope`, `$startCobalt`, `$cobaltBootstrap`, `$cobaltRootScopeName`, `$XArgs` | `CobaltRoot`, `startCobalt`, `cobaltBootstrapSteps`, `cobaltRootScopeName`, `XArgs` | руками, после перегенерации |
| 1.10 | `registerFactory`, `registerAsyncFactory` | `registerTransient`, `registerAsyncTransient` | да |
| 1.10 | `debugResolve`, `debugResolveAsync`, `debugResolveWithParamAsync` | `resolveKey`, `resolveKeyAsync`, `resolveKeyWithParamAsync` | да |
| 1.10 | `debugResolveWithParam(key, param)` | `await resolveKeyWithParamAsync(key, param)` | руками |
| 1.10 | `cobaltShellRoute(...)` | `CobaltShellRoute(...)` | да |
| 1.10 | `layeredTopologicalSort`, `CobaltDependenciesOf` | ничего: они были публичными для генератора и lint-плагина | руками |
| 1.10 | `CobaltScopedChild`, `CobaltWidgetScopeBuilder`, `CobaltStatefulScopeBuilder`, `CobaltScopedStateChild` | ничего: это части scoped-виджетов | руками |
| 1.10 | `CreatedView`, `EventLogView`, `RecordDetailSheet`, `RegistrationView`, `ScopeTreeView` | `CobaltInspectorScreen` | руками |

Имена с `$` пишет генератор, поэтому правила для `dart fix` у них нет. Сначала перегенерируйте
генератором 1.10: он пишет оба имени, и поиск каждого имени с `$` в вашем коде покажет, что
переименовать. Если простое имя `XArgs` занято из-за двух одноимённых классов, форма с `$` и есть
настоящее имя, она не устарела; оставьте её.

### `CobaltScopedStatefulWidget`

Скоуп и состояние становятся двумя виджетами. Состояние не меняется, а `buildScoped` становится
`build`:

```dart
// 1.x
class NoteDetailScreen extends CobaltScopedStatefulWidget {
  const NoteDetailScreen({super.key});

  @override
  void registerScope(CobaltScope scope) =>
      scope.registerLazySingleton<NoteDraft>(const NoteDraftFactory());

  @override
  CobaltScopedState<NoteDetailScreen> createState() => _NoteDetailState();
}

class _NoteDetailState extends CobaltScopedState<NoteDetailScreen> {
  @override
  Widget buildScoped(BuildContext context) => Text(context.cobalt<NoteDraft>().text);
}

// 2.0, и уже на 1.x
class NoteDetailScope implements CobaltScopeBuilder {
  const NoteDetailScope();

  @override
  void build(CobaltScope scope) =>
      scope.registerLazySingleton<NoteDraft>(const NoteDraftFactory());
}

class NoteDetailScreen extends StatelessWidget {
  const NoteDetailScreen({super.key});

  @override
  Widget build(BuildContext context) => const CobaltScopeWidget(
    builder: NoteDetailScope(),
    child: NoteDetailBody(),
  );
}

class NoteDetailBody extends StatefulWidget {
  const NoteDetailBody({super.key});

  @override
  State<NoteDetailBody> createState() => _NoteDetailState();
}

class _NoteDetailState extends State<NoteDetailBody> {
  @override
  Widget build(BuildContext context) => Text(context.cobalt<NoteDraft>().text);
}
```

`loading`, `errorBuilder` и `overrides` переходят в одноимённые параметры `CobaltScopeWidget`, а
`scopeName` становится `name`. Без `name` скоуп называется по билдеру, а не по виджету. С генератором
билдером может быть `@CobaltChildScope`.

### Ошибки

С 1.10 четыре ошибки приходят от среды, а не от графа, и реализуют `Exception`:
`CobaltBootstrapError`, `CobaltInitTimeoutError`, `CobaltWarmUpError` и `CobaltDisposeError`. В 2.0
они, по плану, перестанут быть `StateError` и `CobaltError`, так что `on StateError` и `on CobaltError`
их больше не поймают. Ловите их по собственному типу или через `on Exception`; оба способа работают
уже на 1.10.

На 1.10 `on CobaltError` ловит и `CobaltCycleError`. Ветка `on CobaltCycleError` после
`on CobaltError`, как и `on CobaltDisposeError` после `on Exception`, не выполняется никогда: ставьте
узкую ветку первой.

## С Cobalt 0.x на 1.0

С 0.9 менять нечего: 1.0 — это 0.9 с замороженным API; что это обещает, сказано в разделе
«Совместимость» в [docs/OVERVIEW.ru.md](docs/OVERVIEW.ru.md#совместимость). С более старых 0.x — вот изменения, после которых код перестаёт
компилироваться, от старых к новым; применяйте те, что после вашего релиза.

| С версии | Что изменилось | Что сделать |
|---|---|---|
| 0.2 | `CobaltRegistrationKind`, `CobaltDisposeStage` и `CobaltEventKind` получили значения; `CobaltResolver` — два метода | Добавить ветки в исчерпывающий `switch` — а лучше спрашивать свойства вида (ниже). |
| 0.4 | `CobaltRegistrationKind.asyncParameterized`; `getAsyncWithParam` в `CobaltResolver` | То же. |
| 0.5 | `CobaltRegistrationKind.asyncTransient` | То же. С 0.7 `isRetained`, `takesParam`, `isAsync` и `isBuiltByInit` отвечают на то, что спрашивал `switch`, и продолжают отвечать, когда появляется новый вид. |
| 0.6 | `CobaltRecordingObserver` пишет запись о создании из `onInstanceBuilt` | Подкласс, который переопределял `onInstanceCreated` и вызывал `super` ради записи, переопределяет `onInstanceBuilt`. |
| 0.7 | `CobaltResolver` — `base`-класс | Мок или фейк резолвера становится настоящим скоупом: `cobaltTestRoot()` из `cobalt_test`, с дублёрами, зарегистрированными или переданными как overrides. |
| 0.8 | `CobaltError` — `base`-класс, а все ошибки во всех пакетах — `final` | Ловить как раньше. Класс, который реализовывал или наследовал ошибку Cobalt, становится вашей собственной ошибкой. |
| 0.9 | `CobaltHook` — `base`-класс | `class X implements CobaltHook<T>` становится `final class X extends CobaltHook<T>`; `@override` остаются. |

Изменения поведения, которые компилируются, но на них стоит взглянуть:

- **0.8** — `CobaltLogObserver` больше не создаёт записи ниже своего `minimumLevel`. Приёмник их и
  так не видел; подкласс, фильтровавший в `onRecord`, продолжает работать, а переопределение
  `accepts` делает его дешевле.
- **0.9** — снимок сгенерированного графа получает строки `as <Реализация>` и `adopted: …`.
  Перезапустите с `COBALT_UPDATE_SNAPSHOTS=1` и прочитайте diff перед коммитом.
- **0.9** — `CobaltAppScope` в debug-сборке перезапускает граф на hot reload, изменившем его
  регистрации. `restartOnGraphChange: false` возвращает прежнее поведение.
- **1.0** — `debug*`-члены `CobaltScope` помечены `@experimental`; новые анализаторы сообщают
  `experimental_member_use` там, где ваш код их вызывает. Они могут меняться в минорном релизе —
  подавляйте предупреждение там, где это осознанно. С 1.2 read-only члены вместо этого помечены
  устаревшими в пользу `registrationOf`, `describeTree()` и остального из
  [Inspecting a scope](packages/cobalt/README.md#inspecting-a-scope) и уйдут в 2.0; `@experimental`
  остаются только члены `debugResolve…`.
