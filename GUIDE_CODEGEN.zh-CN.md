<p align="center">
  <a href="GUIDE_CODEGEN.md">English</a> · <a href="GUIDE_CODEGEN.ru.md">Русский</a> · <a href="GUIDE_CODEGEN.zh-CN.md">中文</a> · <a href="GUIDE_CODEGEN.ko.md">한국어</a>
</p>

> 本文档译自 [GUIDE_CODEGEN.md](GUIDE_CODEGEN.md)。英文版为准：若有出入，以英文为准。

# Code-Gen Mode（代码生成模式）

带生成器的 Cobalt：你给类加注解，`build_runner` 写出容器，而这张图在构建出来之前就被检查过。
产物是普通的 Dart 代码，除了 `cobalt` 的公开 API 之外什么都不用——你读得懂它，
而且里面的一切本来都可以手写。

这是本项目一直坚持的不变量，它有一个你会用到的实际后果：生成的容器和别的
`CobaltScopeBuilder` 没有区别，所以手写的注册可以和它组合在同一张图里。这里没有「全有或全无」。

构建步骤为你买到什么，也正是本文的主要内容：

- **图在构建期被检查**——没有人注册的依赖会让构建失败，并一次性点出所有缺口，
  而不是等到某个界面第一个解析到它时才失败；
- **属性注入**——`late final` 字段由生成的 mixin 填充，于是有五个协作对象的类拥有一个空构造函数；
- **二十三条 lint 规则**，在编辑器里抓住其余的问题。

如果这些你都不需要，或者你正在逐步迁移一个已有的容器，那么不用生成器一切照样能跑：
[GUIDE_MANUAL.zh-CN.md](GUIDE_MANUAL.zh-CN.md)。

**本指南用到的词。**

- **作用域（scope）**：一组有自己生命周期的注册，比如整个应用、一次登录会话或一个界面。作用域构成一棵树，子作用域会沿父作用域向上读取，销毁一个作用域会关闭其中构建的一切。
- **注册（registration）**：作用域对某个类型的了解：怎样构建它，以及结果活多久。
- **解析（resolve）**：向作用域要一个实例，用 `get`、`getAsync` 或 `context.cobalt`。
- **生命周期（lifetime）**：实例活多久。单例只构建一次，由作用域持有；transient 每次解析都重新构建，由请求者持有。
- **懒加载（lazy）**：在第一次解析时构建，而不是在作用域启动时。
- **覆盖（override）**：在创建作用域时放进去的注册替代品，主要用于测试。
- **启动步骤（bootstrap）**：必须在构建图之前完成的工作，比如加载配置。

---

## 目录

**写第一个应用，读第 1、2、7、8 节：** 安装、加注解、启动应用、在 widget 中读取。[`examples/hello`](examples/hello) 就是这些内容，放在一个文件里。其余的等需要时再看——每一节只回答一个问题。

**接下来按这个顺序：** 你自己的作用域（gallery 里的「会话作用域」条目和[第 9 节](#9-比应用先结束的作用域)），然后是替换依赖的测试（[`examples/testing_patterns`](examples/testing_patterns) 和[第 18 节](#18-测试)）。[`examples/codegen_basics`](examples/codegen_basics) 展示生成器还能做什么：属性注入、装饰器、每个界面一个作用域。

1. [安装](#1-安装)
2. [你的第一张生成图](#2-你的第一张生成图)
3. [产物长什么样](#3-产物长什么样)
4. [属性注入](#4-属性注入)
5. [图必须是完整的](#5-图必须是完整的)
6. [在生成的根之上做组合](#6-在生成的根之上做组合)
7. [启动 Flutter 应用](#7-启动-flutter-应用)
8. [在 widget 中读取依赖](#8-在-widget-中读取依赖)
9. [比应用先结束的作用域](#9-比应用先结束的作用域)
10. [关闭你注册的东西](#10-关闭你注册的东西)
11. [必须在启动前完成的工作](#11-必须在启动前完成的工作)
12. [来自调用方的值](#12-来自调用方的值)
13. [可选依赖](#13-可选依赖)
14. [不是你写的类型](#14-不是你写的类型)
15. [一张图，多种构建](#15-一张图多种构建)
16. [lint 插件](#16-lint-插件)
17. [观察这张图](#17-观察这张图)
18. [测试](#18-测试)
19. [值得提前知道的坑](#19-值得提前知道的坑)

---

## 1. 安装

运行时会进入应用，生成器永远不会。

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

**这里的下限和另一个模式相同**，所以停在 Flutter 3.38 的应用可以直接从这里开始，
而不必先走 [GUIDE_MANUAL.zh-CN.md](GUIDE_MANUAL.zh-CN.md) 再迁移过来。

随之而来的是一个结果：在 Flutter 3.38 上，你的项目会解析到 `analyzer 10.0.1` 和
`build_runner 2.15.1`，因为 Flutter 在那里把 `meta` 钉在 1.17.0，而更新的 analyzer 需要 `^1.18.0`。
在更新的 Flutter 上则解析到 12.1.0，两种情况下生成的代码完全相同。
完整的一行见 [docs/OVERVIEW.zh-CN.md](docs/OVERVIEW.zh-CN.md#环境要求) 的**环境要求**一节。

纯 Dart 包——命令行工具、服务端、没有 widget 的包——去掉 `cobalt_flutter` 和
`cobalt_test_flutter`。运行时任何地方都不需要 Flutter。

注解随 `cobalt` 一起到来，它会重新导出它们，所以一个 import 就够了：

```dart
import 'package:cobalt/cobalt.dart';
```

可选，且只在你需要时才加：`cobalt_go_router`、`cobalt_bloc`、`cobalt_inspector`，
以及 `cobalt_talker` / `cobalt_logging` / `cobalt_logger` 之一。

---

## 2. 你的第一张生成图

给类加注解。依赖就是构造参数，什么解析什么由生成器算出来。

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

`@cobaltInject` 是懒汉单例——首次解析时构建，由作用域持有。
另外两种生命周期各有自己的常量，完整形式则承载其余配置：

| 注解 | 生命周期 |
|---|---|
| `@cobaltInject` | 懒汉单例 |
| `@cobaltSingleton` | 饿汉单例，构建图时就构建 |
| `@cobaltTransient` | 每次解析都是新实例，不被任何人持有 |

```dart
@CobaltInject(exposeAs: ApiClient, name: 'live', dispose: closeClient)
class LiveApiClient implements ApiClient { ... }
```

`exposeAs` 把类注册在某个接口之下，这样使用方依赖的是 `ApiClient` 而不是实现。
`name` 是限定符，因此同一类型的第二个注册是合法的，用 `get<Logger>(name: 'audit')` 读取。

根作用域在包内任意位置命名一次：

```dart
@CobaltScopeRoot(name: 'app')
class AppScope {
  const AppScope();
}
```

然后生成：

```bash
dart run build_runner build
```

开发时用 `dart run build_runner watch`。产物要提交：CI 会重新生成并在有 diff 时失败，
过时的生成代码就是这样被抓住的，而不是被发布出去。

**一个包一个根。** `cobalt_container` 会把整个包聚合成唯一的 `CobaltRoot`；
同一个包里有两个 `@CobaltScopeRoot` 是生成错误。因此两张互相独立的生成图需要两个包——
这正是本仓库的示例是一个个独立的包而不是文件夹的原因。

---

## 3. 产物长什么样

`lib/cobalt.g.dart`，值得读一遍，好让这个模式不再是黑盒：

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

1.7.0 之前它们叫 `$CobaltRootScope`、`$cobaltRootScopeName` 和 `$startCobalt`；在 2.0 之前，生成器仍会把这些名字写成已弃用的别名。
`CobaltRoot` 继承 `CobaltRootBuilder`，因此带着 `@CobaltScopeRoot` 给出的名字；有 bootstrap 步骤时，
还带一个交出这些步骤的 `bootstrap()`。用法见 [§7](#7-启动-flutter-应用)。

为了便于阅读，这里省略了前缀，但真实文件会给每个导入的名字加上由其 URL 哈希得出的别名——
`_i178.CobaltFactory`。用哈希而不是计数器，是为了让新增一个导入不会把其余全部重新编号，
把一行改动变成整份文件的 diff。

这份产物有四点是刻意为之的：

- **私有 const 工厂类，而不是闭包。** `const` 工厂不持有捕获状态，
  所以第二次启动不可能复用第一张图的对象。
- **注册按拓扑顺序排列**，顺序在构建期算出。被属性注入的字段同样算作边，
  所以 bloc 总是排在它注入的东西之后注册。
- **没有反射，也没有运行时扫描。** 那个文件里有什么，整张图就是什么。
- **`cobaltBootstrapSteps` 是 getter**，而不是存下来的列表，所以重启会拿到新的步骤——见
  [§11](#11-必须在启动前完成的工作)。

生成器用与你的格式检查相同的 `dart_style` 版本来格式化自己的产物，所以两者不会有分歧。

---

## 4. 属性注入

有五个协作对象的类不需要五个构造参数。声明字段，混入生成器写在旁边的 mixin：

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

有三点让这件事是可靠的而不是魔法：

- 字段是 `late final`，因此**只写一次**——再次赋值会抛 `LateError`。
- 它们可以是**私有的**：生成的 mixin 是同一个库的 `part`，因此看得见它们。
- 它们和别的依赖一样是**图的边**，所以排序和完整性检查都把它们算在内。

`part` 指令和 `with _$ClassName` 需要你自己写。忘了 mixin，
`cobalt_missing_injection_mixin` 会在编辑器里告诉你；
把 `@injected` 放在容器根本不注册的类上，则是
`cobalt_injected_field_needs_an_injectable` 来说——因为这两个错误的修法不同。
前一条规则的快速修复在缺少 `part` 指令时也会一并补上。

---

## 5. 图必须是完整的

这就是构建步骤存在的意义。没有人注册的依赖会让构建失败，一次点出所有缺口，
而不是每次重建才报一个：

```
The graph is missing 2 registrations.
  CatalogService requires Repository<User>
  ApiGateway requires HttpClient in dev, test
Annotate the classes that provide them with @CobaltInject, or name them in
@CobaltScopeRoot(provides: [...]) when something outside the generated container
registers them.
```

一切都算作依赖：构造参数、`@injected` 字段，以及 `@CobaltInit(dependsOn:)`。
`@Named` 限定符是键的一部分，所以在只有匿名 `Logger` 的地方请求 `@Named('audit') Logger`
就是一个缺口。每个环境分别检查，所以只在 `dev` 存在的注册无法满足一个同样跑在 `prod` 的依赖方。

同样在构建期被拒绝的还有：同一个键的重复注册、依赖环（并指出这个环）、
同一个包里两个 `@CobaltScopeRoot`，以及 `@CobaltInject` 用在抽象类或没有公开生成式构造函数的类上。

**泛型类**要列出它注册的具体实例化，每个实例化一条注册：

```dart
@CobaltInject(instantiations: [Cache<Note>, Cache<User>])
class Cache<T> {
  Cache(this.store);
  final Store<T> store;
}
```

这会注册 `Cache<Note>` 和 `Cache<User>`，每个都用自己的 `Store<Note>` 或 `Store<User>` 构建。
`name`、`lifetime`、`dispose` 和环境对其中每一个都生效。没有 `instantiations` 的泛型类是构建错误，
因为没有任何地方说明该注册哪些实例化。每一项都要写全所有类型实参（裸写的 `Cache` 会被读成
`Cache<dynamic>` 并被拒绝）。`exposeAs` 不写类型实参：对 `Cache<T> implements Store<T>` 写 `exposeAs: Store`，
每个具体化会以各自的 `Store<Note>`、`Store<User>` 注册。

`@injected` 字段也是同样的用法。类混入带有自身类型参数的生成 mixin，每个具体化都按自己的类型实参读取字段：

```dart
@CobaltInject(instantiations: [Cache<Note>, Cache<User>])
class Cache<T> with _$Cache<T> {
  Cache();

  @injected
  late final Store<T> store;
}
```

`Cache<User>` 读取的是 `Store<User>`；如果没有注册 `Store<User>`，只有 `Cache<User>` 会让构建失败。

泛型在其他任何地方都没问题。`Repository<User>` 和 `Repository<Order>` 是两条独立的注册，
因为 `CobaltKey` 由 `Type` 构成，而它们是不同的类型。

边界值得说老实话：这项检查覆盖的是生成器生成的东西。手写工厂在 `create` 内部解析，
静态分析看不到它将要请求什么——对那些，检查手段是 `cobalt_test` 的 `expectGraphResolves`，
见 [§18](#18-测试)。

---

**围绕容器组合的手写注册遵循同一条规则。** 懒汉式的可以放在 `CobaltRoot().build(scope)` 上面，
依然能解析生成器注册的东西；饿汉式的不行，而且错误会说明这一点——它会指出缺失的类型，
并补充说作用域还在构建中。

## 6. 在生成的根之上做组合

生成器只看得见本包的注解。其余的一切——来自 `--dart-define` 的值、需要作用域本身的对象、
来自别的包的提供者——都放进一个包住生成产物的构建器里：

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

用包裹而不是在 `startCobalt()` 返回之后再注册，才能让它们留在阶段 1 内部——
在异步初始化器运行之前就注册好，而不是等图已经起来了再补上去。

接下来要告诉完整性检查它们的存在，否则会被报成缺失：

```dart
@CobaltScopeRoot(name: 'app', provides: [SessionManager, CobaltEnvironment])
class AppScope {
  const AppScope();
}
```

承诺本身不注册任何东西，只是说明会有别人来注册。
`CobaltProvided(Logger, name: 'audit')` 承诺的是一个命名注册。
承诺了却没有真的去注册，你就又回到了运行期故障——这份列表是你做出的声明，
不是生成器能够核实的东西。

改由作用域在 builder 运行完之后检查：被承诺却没人注册的类型会以 `onPromiseBroken` 报告给观察者，
在日志和 `cobalt_inspector` 里是一条警告，debug 构建下还会出现在 IDE 控制台。它不是错误，
因为单独启动 `startCobalt()` 或 `CobaltRoot` 的测试是有意不兑现承诺的。

---

## 7. 启动 Flutter 应用

根作用域由 `CobaltAppScope` 持有：构建图、发布到 widget 树、卸载时销毁，
并把启动失败变成一个带重试的界面，而不是一个还没画出第一帧就死掉的应用。

把它放进 `MaterialApp.builder`，不要放在 `MaterialApp` 之上。在那里它位于 `Theme`、
`Directionality` 和 `Localizations` 之下，于是 `loading` 和 `errorBuilder` 就是普通界面，
而不是第二个 `MaterialApp`：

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

`bootstrap` 是函数而不是列表，生成器把 `cobaltBootstrapSteps` 写成 getter 也是同一个原因：
步骤持有资源，重启必须拿到新的。

没有自己的包装类时，生成的根同时带着这两样东西。作用域无需 `rootName` 就会采用
`@CobaltScopeRoot` 给出的名字，而 `bootstrap()` 每次调用都交出新的步骤：

```dart
builder: CobaltAppScope.builder(
  root: const CobaltRoot(),
  bootstrap: const CobaltRoot().bootstrap,
),
```

名字会自动采用，步骤不会，所以不传 `bootstrap` 就启动应用的 widget 测试依然不会运行它们。在 debug 构建中，带步骤的根如果在没有步骤的情况下启动，`CobaltAppScope` 会打印一条提醒；传 `bootstrap: () => const []` 表示这是有意的。

`CobaltAppScope.of(context).restart()` 重建整张图——同一个调用也用于重试失败的启动。

在 Flutter 之外，全部内容就是 `await startCobalt()`。

`startCobalt(initTimeout: ...)` 为阶段 1 设定时限——超时后启动以 `CobaltInitTimeoutError` 失败，并列出尚未构建完成的项。
详见 Manual Mode 第 8 节。

---

## 8. 在 widget 中读取依赖

```dart
final repository = context.cobalt<Repository>();
final formatters = context.cobaltAll<NoteFormatter>();
final editor = context.cobaltWithParam<NoteEditor, NoteEditorArgs>((id: 7, draft: true));
final scope = context.cobaltScope;
```

每一个都从 widget 之上**最近**的作用域开始解析，然后逐级向上；
因此流程作用域或会话作用域中的注册，会对其内部的一切遮蔽根作用域的同名注册。

有一件事最好在被它咬到之前知道：`Navigator.push` 用的是 navigator 的 context，
而不是发起 push 的那个 widget 的 context。如果一个界面读取的 provider 位于发起 push 的界面**内部**，
那么它就地挂载时解析正常，被 push 打开时就会抛 `CobaltNoScopeError`。
这种情况下请显式传入作用域，或者在 provider 之下 push。

---

## 9. 比应用先结束的作用域

生成器写出根，而比应用更短的作用域（会话、流程、界面）只要你声明了，它也会写。
`@CobaltChildScope` 标记类给作用域命名，并说明它打开时带着什么；`scope:` 把一个类放进去：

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

生成器据此写出 `SessionScope`，一个注册 `user` 和 `Draft` 的 `CobaltScopeBuilder`。
构建像检查根一样检查它：`Draft` 可以注入会话和应用注册的东西，应用里的任何东西都不能注入 `Draft`，
有缺口就让构建失败并指出两边。在另一个子作用域之下打开的作用域，用 `@CobaltChildScope(parent: Session)` 说明；如果在别处打开，观察者会收到 `onScopeParentMismatch`，日志和 `cobalt_inspector` 里会出现警告，早于第一个缺失的注册报错。
会话里放什么、何时结束，仍然由你决定：注解对这两者都不作声明。

标记的值按其类型注册。裸的 `String`、`int`、`double`、`num` 或 `bool` 会交给作用域里每个请求该类型的类，
并遮住应用注册的同类型无名注册。给它起名，并按同一个名字注入：

```dart
@CobaltChildScope()
class OrderFlow {
  const OrderFlow(@Named('orderId') this.orderId);
  final String orderId;
}
```

`@Named` 写在字段上也可以。`cobalt_marker_value_needs_a_name` 会指出没有名字的值。

标记类的名字不带 `Scope`，由生成器补上；把标记类命名为 `SessionScope` 会得到 `SessionScopeScope`，构建会拒绝。
装饰器放在它的目标注册的地方：在根里；对于只有子作用域注册的类，则放在每个这样的子作用域里，并注入从那个作用域能看到的东西。钩子加在根里，本来就能看到子作用域构建的东西。手写的 `CobaltScopeBuilder` 依然可以和生成的并存，用的是同一套公开 API。

### 会话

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

`CobaltScopeHolder` 一次只持有一个会话：`open` 会关闭之前那个，每次 `open` 和 `close` 都在之前的调用之后执行。所以登录还在启动时到来的退出会关闭这个会话，而不是扑空后让它一直开着。

`open` 在应用之下压入作用域，在它上面运行 `SessionScope`，并等待 `init()`；其中任何一步抛出异常，
作用域都会在错误到达你之前被销毁。

登出就是 `await scope.dispose()`。没有仓储去订阅会话流，
也没有领域接口被迫长出一个它并不想要的 `reset()`。

`open` 打开的作用域不在 widget 树里。在它下面，`context.cobalt<T>()` 读的仍是应用作用域，只有会话注册的东西会以 `CobaltNotRegisteredError` 失败。把会话发布给需要它的 widget：

```dart
CobaltHeldScope(
  holder: session,
  absent: const SignInScreen(),
  child: const HomeScreen(),
)
```

新的会话会让 `child` 从头开始：它的状态，以及在旧会话下打开的页面作用域，都会被关闭并为新用户重新创建。

如果会话的寿命恰好等于界面的一部分，就让一个 widget 拥有它。widget 挂载时打开，卸载时销毁：

```dart
CobaltScopeWidget(builder: SessionScope(user), child: const HomeScreen())
```

另一个用户登录时，控件会用值不同的 `SessionScope` 重建。生成的 builder 按这些值比较，所以控件会关闭旧会话，为新用户打开一个新会话。手写的 builder 只读一次：改为给控件 `key: ValueKey(user.id)`。

标记值按 `==` 比较，因此没有自己的 `==` 的值（例如每次重建都新建的 `User(...)`）每次都会重新打开会话，debug 构建会在控制台中提示这一点：给这个值实现 `==`，或者改为传入它的 id。

### 界面

```dart
@CobaltChildScope()
class Screen {}

CobaltScopeWidget(
  name: 'counter-screen',
  builder: const ScreenScope(),
  child: const Counter(),
)
```

挂载时创建，卸载时销毁。作用域要等 `init()` 完成后才发布，
所以即使是完全同步的图也会渲染一帧 `loading`。

这里正是 `@cobaltTransient` 体现价值的地方：瞬态对象每次解析都会重建、不被任何人持有，
所以给它一个属于自己的作用域，才是给了它一个生命周期和一个销毁点。

### 导航流程

用 `cobalt_go_router`，生命周期由流程决定，而不是由「你记得放上去的那个 widget」决定：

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

在 `summary` 与 `payment` 之间导航共用同一个作用域，离开流程则销毁它。
`identity` 回答的是路由自己判断不了的那个问题：`/orders/1` 和 `/orders/2` 算不算同一个流程。

路由表**只构建一次**，和 router 一起。对 go_router 来说，新的 `CobaltShellRoute` 实例就是另一个流程，
所以每帧重建这个列表就等于每帧重建作用域。

标签页是同样的做法——`CobaltStatefulShellRoute` 和 `CobaltStatefulShellBranch`——
但有一点值得直说：分支是被保持**存活**，不是被保持**可见**。
go_router 会在屏幕外保留分支的 navigator，所以标签页的作用域活到 shell 关闭为止，
而不是活到你切走为止。

---

## 10. 关闭你注册的东西

作用域按**创建**顺序倒序释放它持有的东西，而不是按声明顺序——这个区别正是手写容器里的 bug。
Dart 没有结构化类型，所以光有一个签名相同的 `dispose()` 方法是不够的：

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

对于你改不了的类型——来自 SDK、来自别的包、藏在基类后面——在注解里指明如何关闭。
它接受一个顶层函数，因为注解的参数必须是常量：

```dart
Future<void> closeClient(http.Client client) => client.close();

@CobaltInject(dispose: closeClient)
class ApiClientHolder { ... }
```

`dispose:` 只在作用域会持有的注册上才有意义。用在 `@cobaltTransient` 或带 `@CobaltParam` 的类上
是构建错误，而不是一个永远不会被调用的回调，因为瞬态对象不归作用域关闭。

### 看着像可关闭、其实不是的 Flutter 类型

`ChangeNotifier.dispose` 与 `Disposable.dispose` 完全一致，但作用域依然看不见它。明说即可：

```dart
@cobaltInject
class Filters extends ChangeNotifier implements Disposable {}
```

对 bloc 来说，`cobalt_bloc` 就是那一行：

```dart
@cobaltInject
class CounterCubit extends Cubit<int> with CobaltBloc {
  CounterCubit() : super(0);
}
```

mixin 够不着的地方，用 `@CobaltInject(dispose: closeBloc)`。

之后交给 widget 树时请用 `BlocProvider.value`，绝不要用 `BlocProvider(create:)`：
后者会在卸载时关闭别人交给它的对象，而此时作用域仍然持有它，下次解析就会把一个死对象交出去。

`cobalt_registration_is_never_released` 会在编辑器里抓住上述所有情况：
已注册的类带有作用域看不见的 `dispose()` 或 `close()`。

### 当销毁出错时

它按设计是尽力而为的。抛异常的步骤会被记录，其余的照常执行；整棵树共用一个截止时间；
作用域最终一定会到达 `disposed`。没做完的事列在 `CobaltDisposeError` 里——
`failures`、`timeouts`、`hasTimeout`。

第二次 `dispose()`，以及父作用域关闭一个已在销毁中的子作用域，都会等待进行中的销毁，并且不带错误地完成：
只有发起销毁的那次调用会抛出 `CobaltDisposeError`，也只有它的 `timeout` 生效；父作用域到了自己的截止时间
仍会停止等待。在这次销毁内部发起的调用——来自 `AsyncDisposable.dispose` 或观察者——会立即返回，而不是等待自己。

`adopt` 把「不是依赖、但生命周期绑在作用域上」的对象挂上去：

```dart
scope.adopt(subscription, dispose: (it) => it.cancel());
```

---

## 11. 必须在启动前完成的工作

两个阶段，回答的是不同的问题。

**阶段 0 —— `@CobaltBootstrap`。** 在容器存在之前：平台绑定、远端配置，
以及这张图本身所需要的一切。步骤严格按顺序执行——先按 `order`，再按名字，这样产物才稳定——
且无法注入任何东西，因为还没有可注入的来源。构造函数带必填参数的 bootstrap 步骤是构建错误，
而 `cobalt_bootstrap_step_cannot_inject` 会更早告诉你。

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

跑完之后，根作用域会「收养」这些步骤：打开过资源的步骤会随作用域一起关闭——
而且是最后关闭，排在建立于其之上的一切之后。若某个步骤失败，
已经跑完的那些会按倒序释放，然后错误才被重新抛出。

**阶段 1 —— `@CobaltInit`。** 在容器内部：异步单例，按依赖顺序构建。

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

`AsyncInitializable` 就是这个注解所隐含的接口。真正必需的只有 `init()` **方法**本身——
解析器和 lint 规则都是按名字找它的——但把接口声明出来能让契约对读者可见，
而且每一条「缺少 `init()`」的错误提示都是这么建议的。

生成的工厂会构造对象、等待 `init()`，并把它注册为异步单例，
`dependsOn` 被翻译成一组 `CobaltKey`。同一层上互不相关的初始化器通过 `Future.wait` 一起跑，
只有真正存在依赖的才会等待。

构造函数参数本身就是一条排序的边。当它取的是同一作用域的异步注册时，生成器会把那个键加进 `dependsOn`，
所以上面的 `SearchIndex` 不用写也会等 `Database`。父作用域注册的依赖什么都不用做：父作用域在子作用域打开前已完成
自己的 `init()`。替换依赖的 override 也不会让启动失败，只要它不做异步构建，或者是 `.asyncSingleton`：
作用域不等待被 `.value` 替换的键，而对 `.asyncSingleton` 会像对原注册一样等待。用 `.lazyAsync` 或
`.asyncTransient` 替换这样的依赖会让启动失败，因为生成的使用方用同步的 `get` 读取它。

手写的 `dependsOn` 是排序的边，不是注入，并会与推导出的边合并。只为排序、没有对应注入时手写它，以及生成器不处理的
三种情况：

- **可空**参数：在没有 `Database` 的构建里 `Database?` 得到 `null`，那里的边会让启动失败；
- **具名**依赖 `@Named('main') Database`：`dependsOn` 列的是类型，不是名字；
- 只在该类**部分**环境中是异步的依赖。

`@injected` 字段也不参与排序。指向一个已注册但**不是**异步的键是构建错误，而不是它看起来的那种静默空操作：
没有构建可等。

`CobaltApplication.start` 在两个阶段都完成后才返回，
所以没有 `allReady()` 要调用，也没有「已注册但尚未就绪」这种状态需要你去推理。

### 第一次被请求时才构建

阶段 1 在启动时构建所有东西。对于一个开销很大、与应用同寿、却只有少数界面需要的对象，
把它标为惰性，在第一次 `getAsync` 之前什么都不会构建：

```dart
@CobaltInit(lazy: true)   // 或 @cobaltLazyInit
class SearchEngine implements AsyncInitializable {
  SearchEngine(this._index, this._clock);

  final Model _index;     // 它本身也是惰性的——生成的工厂会等待它
  final Clock _clock;     // 普通注册，照常读取

  @override
  Future<void> init() async => _index.warmUp();
}
```

在返回 `Future` 的模块成员上，写法是 `@CobaltInject(lazyInit: true)`。

生成器用 `registerLazyAsyncSingleton` 注册它，它的工厂会为每个同样是惰性的依赖等待 `getAsync`。
有三种情况是构建错误，因为否则每一种都会在设备上失败：

- 同步或急切异步的类注入了一个惰性注册——在有人等待之前没有东西可以交给它；
  把依赖方也改成惰性，或在需要的地方用 `getAsync` 解析；
- 任何类上惰性类型的 `@injected` 字段——字段是同步填充的；
- 指向惰性注册、或声明在惰性注册上的 `dependsOn`——`dependsOn` 排序的是 `init()`，
  而惰性注册不是由 `init()` 构建的。

运行时的行为与手写模式指南中描述的一致：并发调用共享同一次构建，失败的构建由下一次调用重试，
第一次 `getAsync` 之前调用 `get` 会抛出 `CobaltLazyAsyncError`，销毁会等待进行中的构建。
在组件里，`CobaltAsyncBuilder<SearchEngine>` 在第一个界面构建它时显示 `loading`，之后每个界面都会直接渲染。


想让它在界面打开前就准备好，就预热它：`CobaltAppScope(warmUp: [CobaltKey(SearchEngine)])` 在图就绪后立即启动构建，
位于应用之后而不是 `loading` 之后；`scope.warmUp([...])` 在任何其他地方做同样的事。期间请求它的界面会等待这次构建，
而不是再启动一次，失败会一起作为 `CobaltWarmUpError` 报告。


### 每次调用都重新构建

瞬态的 `@CobaltInit` 类由每次 `getAsync` 构建：每次调用都构造它、等待 `init()`，然后交出去。作用域一个也不持有。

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

在返回 `Future` 的模块成员上，同样写 `@cobaltTransient`。生成器用 `registerAsyncTransient` 注册它，
它的工厂对每个惰性依赖都通过 `getAsync` 等待。与惰性注册相同的三件事会让构建失败——同步或 eager 异步类注入它、
它类型的 `@injected` 字段、以及指名它的 `dependsOn`——另外还有类本身上的两件：`lazy: true`，因为惰性注册是
一个共享实例；`dependsOn`，因为它不是由 `init()` 构建的。`dispose:` 会像在任何瞬态上一样被拒绝。

---

## 12. 来自调用方的值

对象的一半来自图，另一半来自构建它的人。把容器无从知晓的那一半标出来：

```dart
@cobaltInject
class Greeting {
  Greeting(this._config, {@cobaltParam required this.name, @cobaltParam required this.loud});

  final Config _config;
  final String name;
  final bool loud;
}
```

**被标记的参数永远来自调用方——即使容器本来就能构建它。**
无论 `Draft` 是否已注册，`@cobaltParam Draft draft` 都会把 `Draft` 放进 record，完整性检查也不再要求它。
这正是标记的含义；对「标记了图本来就有的东西」没有任何诊断——所以当某个值不再送达时，先看这里，再看注册。

生成器会在容器旁边把参数类型写成一个具名 record，并注册为参数化工厂：

```dart
// typedef GreetingArgs = ({String name, bool loud});
final greeting = context.cobaltWithParam<Greeting, GreetingArgs>((name: 'Cobalt', loud: false));
```

早期版本的 `$GreetingArgs` 写法仍可编译，但已标记为弃用，将在 2.0 移除。如果两个类会得到同一个普通名字，生成器仍像以前一样只生成带 `$` 的名字。

即使只有一个参数也用具名 record 而非位置式：加第二个参数改变的是这个类型的内容，
而不是它的名字或调用处的形状。

生成器强制两条规则：

- 被标记的参数**不参与**完整性检查，也不参与排序。没有人会去注册一个 `String`，也不该去试。
- 它们必须是 **required 或可空**的。record 没有默认值，
  所以 `@cobaltParam this.draft = false` 会让调用方仍然必须传 `draft`，而你写的默认值形同虚设。
  这是构建错误，而不是一个意外。

用普通的 `get<T>()` 去解析会抛 `CobaltParamRequiredError`；传错类型会抛 `CobaltParamTypeError`，
并点明键和两个类型。


### 异步构建

在 `@CobaltInit` 类上构建是异步的。每次调用都会构造它、等待 `init()`，然后交出：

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

生成器会写出 `CobaltAsyncParamFactory` 并用 `registerAsyncParamFactory` 注册。它按调用构建，
从不在阶段 1 构建，所以构建会拒绝这种类上的 `lazy: true` 和 `dependsOn`，也拒绝指向它的
`dependsOn`；它的工厂通过 `getAsync` 等待惰性依赖。

---

## 13. 可选依赖

写法就是类型上的一个 `?`——没有对应的注解，因为没有 `?` 的话字段本来也装不下 null：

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

两者都通过 `getOrNull` 解析，所以没有注册 `Telemetry` 的图会注入 null，而不是让构建失败。

可空性不属于注册**键**——`Foo?` 读的仍然是 `Foo` 的注册——
而当确实有人注册它时，可选依赖依然是一条排序的边。`getOrNull` 只在「没有注册」时返回 null：
在 `init()` 之前请求异步单例仍然会抛异常，因为「尚未就绪」和「根本没有」是两回事。

**默认值**是让构造参数变成可选的另一种方式。如果图里没有任何东西注册它的类型，生成器会在调用时省略它，于是默认值生效；如果有注册，它就像其他依赖一样被注入：

```dart
@cobaltInject
class Api {
  Api(this.client, {this.retries = 3});

  final HttpClient client;
  final int retries;
}
```

`retries` 得到 3，因为没有人注册 `int`。位置参数只能从末尾开始省略：带默认值的位置参数后面如果还有要注入的参数，仍然是构建错误，错误信息会建议把它改成命名参数。

---

## 14. 不是你写的类型

`@CobaltInject` 加在类上，所以它只够得着你自己的类。其余一切的入口是模块——
别的包里的客户端、SDK 交给你的值：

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

类上的注解本身不携带任何配置：每个成员用和类一样的注解配置自己的注册——
生命周期、`name`、`exposeAs`、`dispose`、环境——其参数像构造参数一样被解析。

规则，每条都有其理由：

- 这个类需要一个无参的公开 **`const` 构造函数**，这样生成的工厂就持有
  `const NetworkModule()`，不带任何状态。
- 返回 **`Future<T>` 是唯一的异步信号。** 这样的成员成为异步单例，
  异步成员之间的顺序由生成器算出来，而不是你手写。
- 成员**不能是抽象的。**「用类自己的构造函数来构建它」正是 `@CobaltInject` 已有的含义，
  不需要第二种说法。
- 成员上**不允许** `@CobaltParam`。模块注册的是不是你写的类型，
  而来自调用方的值属于一个你自己写的类。

成员参与类所参与的一切：重复检测、拓扑排序，以及完整性检查。

### 包装一条注册

`@CobaltDecorates` 在不改动类本身的情况下包装一条注册交出的对象——日志、重试、缓存，
或者给另一个包里的客户端加一层指标：

```dart
@CobaltDecorates(ApiClient)
class LoggingApi implements ApiClient {
  LoggingApi(this._inner, this._log);

  final ApiClient _inner;
  final Logger _log;
}
```

这个类本身不会被注册。生成器会围绕它生成一个 `CobaltDecorator`，并在 `build()` 里写入
`scope.decorate<ApiClient>(...)`，所以每一次 `get<ApiClient>()`——包括注入的字段——拿到的都是包装。
`examples/codegen_basics` 里 `Repository` 上就有一个。

规则如下，每条都有原因：

- 这个类**实现目标类型**，构造函数里**恰好一个**该类型的参数：被包装的实例。其余参数从拥有这条注册的
  作用域解析，`@Named` 同样适用。`@CobaltParam` 会被拒绝——装饰器由作用域应用，没有调用点。
- **`@injected` 字段**与任何类上一样可用：混入生成的 `_$ClassName`，生成的装饰器会在构造之后立即用同一个
  resolver 填充它们。在下面的每项检查里，它们都算作装饰器的依赖。
- 同一条注册的两个装饰器需要 **`order:`**，数值小的在里层。构建不会去猜，也不接受两个相同的顺序。
  环境互不相交的装饰器之间不存在竞争。
- 目标必须**在装饰器生效的每个环境里都已注册**，或者列在 `provides:` 里。它的依赖和任何类一样经过完整性检查，
  而需要某个依赖于自身目标之物的装饰器就是一个循环。
- 装饰器**不能接收惰性 async 注册**：它在实例被交出时同步执行。包装惰性注册没有问题。
- 在阶段 1 期间解析被装饰注册的 async 类，会**等待装饰器所解析的东西**。生成器把它加进这个类的
  `dependsOn`——加在使用方而不是目标上，所以覆盖目标不会让这份等待丢失。

运行时它与 Manual Mode 中的 `decorate` 完全相同：被持有的注册只装饰一次并共享结果，覆盖会像它替换的那条注册一样被装饰，
作用域关闭的是内层实例，从不关闭装饰器。

`@CobaltDecorates(ApiClient, allNames: true)` 包装**该类型的所有注册**，不论是否具名，生成的是
`scope.decorateAll<ApiClient>(...)`。它不能与 `name:` 一起用，在它生效的每处都至少要有该类型的一条注册，
并与它所包装的每条注册的装饰器一起竞争 `order:`。

根注册的装饰器留在根里。注册同一个键的子作用域会遮住它，子作用域交出的实例不会被包装：
`@CobaltDecorates` 没有 `scope:` 可以伸到那里。把注册从子作用域去掉，或给它另一个名字
（`allNames: true` 时只有去掉才有用）；`cobalt_decorator_misses_a_shadowing_scope` 会指出漏掉这种
作用域的装饰器。没有把握时它保持沉默：带 `@CobaltEnvironment` 的注册、读不出的名字、同名的两个类型。


**钩子。** 在继承 `CobaltHook<T>` 的类上加 `@cobaltHookAll`，会把它加进生成的根作用域——
`scope.hookAll<T>(...)`，生成在所有注册之前，因此 eager 注册也会经过它。它在图构建的每一个 `T` 上运行，
不论由哪条注册构建，而且不能替换实例（装饰器为什么做不到，见 Manual Mode 第 3 节）。这个类需要一个
没有必填参数的构造函数：钩子在任何东西构建之前就被添加，还没有东西可注入；它需要的东西从 `onBuilt`
收到的 `resolver` 中解析。多个钩子按 `order:` 添加，再按类名；`@CobaltEnvironment` 像限制任何注册一样限制它。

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

## 15. 一张图，多种构建

在确实需要「这次构建要换一个实现」之前，可以跳过本节。
从不写 `@CobaltEnvironment` 的项目只有一张图，所有注册都属于它，`startCobalt()` 连参数都不带。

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

注解是重复书写而不是接受一个列表：一个注册属于一个环境的*集合*，而启动时只挑*一个*。
`dev`、`stage`、`prod`、`test` 是常量，不是封闭集合——`@CobaltEnvironment('canary')` 行为完全一样。

生成的容器把这个选择作为一个字段，并只给受限的注册加上守卫——这正是你会手写的东西：

```dart
if (environment.matches(const <String>{'dev', 'test'})) {
  scope.registerLazySingleton<ApiClient>(const _FakeApiClientFactory());
}
```

由此有三点：

- **它自始至终都是可选的。** 只有当某处指定了环境时这个参数才会出现，
  而且即便如此也默认为 `CobaltEnvironment.defaultEnvironment`——未被切分的图所处的那唯一一个环境。
  这个默认值只匹配无环境限制的注册，所以启动一张被切分的图而不做选择，
  会让被切分的类型没有注册，第一次解析就会失败并说明原因，而不是悄悄交回错误的类。
- **不会有东西被注册两次。** 同一个键的两个注册若环境有交集，就是构建失败并同时点名两者——
  其中一个根本不写环境的情况也算在内，因为无限制的注册在任何地方都存在。
- **完整性按环境分别检查**，所以只在 `dev` 存在的注册无法满足一个同样跑在 `prod` 的依赖方。

bootstrap 步骤同样接受环境。只要其中任何一个用到，`cobaltBootstrapSteps` 就变成所选环境的函数，
被跳过的步骤既不会运行，也不会被收养。

子作用域会继承环境。生成的根会把构建它时用的环境记在自己的作用域上，即 `scope.environment`；生成的子作用域 builder 如果没有收到环境，就从那里取：在为 `prod` 启动的根之下，`SessionScope(user)` 会注册会话里的 `prod` 类。`SessionScope(user, environment: CobaltEnvironment.dev)` 会为这个作用域及其下面的作用域覆盖它。手写的 builder 也用同样的方式读取 `scope.environment`。

`cobalt_environment_needs_a_registration` 会抓住这种情况：`@CobaltEnvironment` 落在一个
没人注册的类上，此时它静默地什么也不做。

---

## 16. lint 插件

二十三条规则，建立在生成器所用的同一套解析层之上，
因此错误会在编辑器里出现，而不是非等到 `build_runner` 跑完。

```yaml
# analysis_options.yaml
plugins:
  cobalt_lint: ^1.0.0
```

| 规则 | 捕捉什么 |
|---|---|
| `cobalt_missing_injection_mixin` | 容器会注册或作为装饰器应用的类上有 `@injected` 字段却没有 `with _$ClassName` |
| `cobalt_injected_field_needs_an_injectable` | 容器既不注册、也不作为装饰器应用的类上有 `@injected` 字段 |
| `cobalt_param_needs_an_injectable` | 容器根本不注册的类上有 `@CobaltParam` |
| `cobalt_injected_field_must_be_late_final` | `@injected` 用在可变、非 late 或静态字段上 |
| `cobalt_injectable_must_be_constructible` | `@CobaltInject` 用在抽象类或没有公开生成式构造函数的类上 |
| `cobalt_init_requires_init_method` | `@CobaltInit` 用在没有 `init()` 的类上 |
| `cobalt_bootstrap_requires_run_method` | `@CobaltBootstrap` 用在没有 `run()` 的类上 |
| `cobalt_bootstrap_step_cannot_inject` | 构造函数带必填参数的 bootstrap 步骤 |
| `cobalt_environment_needs_a_registration` | `@CobaltEnvironment` 用在无人注册的类上 |
| `cobalt_dependency_is_not_registered` | 包内无人注册的被注入依赖，或无人注册的装饰器目标或依赖，或只有该类看不到的子作用域才注册的依赖 |
| `cobalt_dependency_cycle` | 最终依赖到自身的可注入类，包括经由它的装饰器 |
| `cobalt_registration_is_never_released` | 已注册的类带有作用域看不见的 `dispose()` 或 `close()` |
| `cobalt_resource_is_never_closed` | 注册项持有需要关闭的东西，却没有提供关闭它的办法 |
| `cobalt_lazy_registration_injected_synchronously` | 惰性异步注册被注入到无法等待它的地方——同步或 eager 构造函数、`@injected` 字段，或装饰器 |
| `cobalt_async_transient_read_synchronously` | 对异步瞬态调用 `get`、`getOrNull`、`getAll` 或 `context.cobalt`——必然抛出；应改用 `getAsync` |
| `cobalt_read_does_not_match_registration` | 必然抛出的读取：对需要调用方传值的注册调用 `get`、`getAsync` 或 `context.cobalt`，对根据该值异步构建的注册调用 `getWithParam`，或对不需要值的注册调用 `getWithParam` |
| `cobalt_depends_on_lazy_registration` | `@CobaltInit(dependsOn: [...])` 指向惰性异步注册，而 `init()` 从不构建它 |
| `cobalt_override_needs_type_argument` | `CobaltOverride` 或 `CobaltParamOverride` 没写类型参数，替换哪个键就由 Dart 推断 |
| `cobalt_decorator_misses_a_shadowing_scope` | 根注册的装饰器，而子作用域也注册了同一个键，于是子作用域交出的实例没有包装 |
| `cobalt_marker_value_needs_a_name` | `@CobaltChildScope` 标记中没有 `@Named` 的 `String`、`int`、`double`、`num` 或 `bool` 值 |
| `cobalt_hook_added_too_late` | 在同一作用域上、同一级联或同一代码块中较早处已有 eager 注册或 `get` 之后才调用 `hookAll`——作用域会以 `CobaltHookError` 拒绝；请在任何构建之前添加钩子 |
| `cobalt_registration_is_not_generated` | 上次构建之后才加注解、`lib/cobalt.g.dart` 里还没有的已注册类：运行 `build_runner` |
| `cobalt_bloc_provider_closes_a_scoped_bloc` | `BlocProvider(create:)` 交出从作用域读取的 bloc，会在作用域仍持有它时把它关掉：应使用 `BlocProvider.value` |

其中七条规则还在 IDE 里提供快速修复：它会替你补上缺少的 `late final`、mixin、`@cobaltInject`、
`lazy: true` 或 `implements Disposable`。哪条规则修复什么，见
[包的 README](packages/cobalt_lint/README.md#quick-fixes)。

配置它有两件事会实打实地耗掉你的时间：

1. `plugins:` 一节**只在包或 workspace 的根目录生效**。放在嵌套的 `analysis_options.yaml` 里
   会被静默忽略——没有错误，也没有诊断。同理，`dart analyze <嵌套/目录>` 也不会应用它；
   请分析 workspace 根目录。
2. 分析服务器会按上下文缓存插件的构建产物。「规则不触发」通常意味着构建产物过期，
   而不是规则写错了：碰一下插件的文件，或者重启分析服务器。

最后两条规则回答的问题生成器也会回答，只是更早、而且不需要一次完整构建。
它们刻意比生成器更沉默：它们读的是包的语法索引，所以在索引无法确定的地方，
它们选择沉默，而不是去报告一个其实没问题的东西。构建是权威，编辑器是快速通道。

---

## 17. 观察这张图

观察者能看到作用域出现、实例被构建、启动完成、销毁失败。
在创建图的地方传入它们；之后压入的每个作用域都会继承。

`startCobalt()` 不接受观察者——它是那条捷径。一旦需要观察者，
就走你本来就在组合的那个构建器：

```dart
final scope = await CobaltApplication.start(
  root: const NotesScope(notesEnvironment),
  bootstrap: cobaltBootstrapSteps(notesEnvironment),
  rootName: cobaltRootScopeName,
  observers: [CobaltLogObserver(const CobaltDeveloperLogSink())],
);
```

在 Flutter 应用里，它就是 `CobaltAppScope.builder` 的 `observers:` 参数。

回调收到的是 `CobaltScopeRef` 和 `CobaltKey`——描述符，不是活对象——
而回调里抛出的异常会被吞掉：观察不能有能力破坏被观察者。
解析不会被上报：命中缓存是热路径，值得看见的是实例**被构建**这件事。
每次构建都会计时：`onInstanceCreated` 之后紧跟 `onInstanceBuilt`，带上它耗费的时间——从调用工厂起的全部耗时，
包含途中解析的其他构建和每一次 `await`——日志观察者会把它写进同一行。

在它之前，`onInstanceSelfTime` 会说明其中有多少是构建自身花的时间，不含它等待的其他构建；日志记录以 `selfTook` 携带这个值。真正能找出慢在哪里的是这个数：一个解析了慢依赖的类，它的总耗时大部分属于那个依赖。

| 包 | 形态 |
|---|---|
| `cobalt_talker` | 观察者，每个事件家族一种带颜色的日志类型 |
| `cobalt_logging` | 基于 dart.dev `logging` 的 sink |
| `cobalt_logger` | 基于 `logger` 的 sink |

其余都是一个回调的事，所以不会有哪个日志库因为没人写适配包而被挡在外面：

```dart
CobaltLogObserver(CobaltLogSink.from((r) => myLogger.debug(r.message)))
CobaltLogObserver(CobaltLogSink.from((r) => gelf.send(r.toStructured())))
```

记录不只是一个字符串：`level`、`scope`、`key`、`error`、`stackTrace` 和 `kind` 都在里面，
而 `kind` 是一个值——`CobaltEventKind.scopeInitFailed`，而不是一句还得你去解析的话。

### 启动把时间花在了哪里

`CobaltStartupObserver` 收集 bootstrap 步骤，以及启动在根作用域里构建的东西（eager 单例和异步单例），并在启动返回后汇总：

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

大部分时间在等待的构建不是该优化的那个：去看它在等什么。之后由某个屏幕构建的惰性单例不算启动的一部分。在 Flutter 中，把它传给 `CobaltAppScope` 的 `observers:`，等第一个屏幕出现后读取 `report`。

### 崩溃上报是另一种形态

让一份报告有用的不是异常本身，而是图在那之前正在做什么。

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

线索是一个 20 条记录的环形缓冲，各个级别都收，包括日志 sink 会丢掉的逐实例记录。
阈值是 `error` 而不是 `warning`：销毁失败确实意味着泄漏，
但每次小磕碰都去惊动一个付费服务，正是报告从此没人看的原因。用 `reportAt` 调低它。

### 运行时，直接在屏幕上

```dart
final log = CobaltInspectorLog();

// observers: [log]

CobaltInspectorScreen(log: log, scope: context.cobaltScope)
```

三个标签页：带生命周期与归属的实时作用域树；实际已经构建出来的东西，附每次构建的耗时并标出慢的；
以及上报过的一切，可搜索、可暂停。打开树不会构建任何东西——
为了显示而去实例化一个懒汉单例，就等于改变了你本来要看的东西。

---

## 18. 测试

第一件要知道的事是个坑，而不是 API。`testWidgets` 在 fake-async 区域里执行测试体，
初始化器里的 `Future.delayed` 在那里永远不会完成。**请在 `setUp` 里构建图**，
把针对整张图的断言放在普通的 `test` 里。

```dart
late CobaltScope scope;

setUp(() async {
  scope = await cobaltTestScope(root: const CobaltRoot());
});
```

生成的构建器可以直接放进去，和应用用它的方式一模一样。
`cobaltTestScope` 和 `cobaltTestRoot` 会随测试一起销毁——这恰恰是最容易漏掉的一步，
而漏掉它不会报错，只会泄漏到下一个测试里。

### 覆盖依赖

把替换交给生成的启动函数，或者交给调用它的测试辅助函数。它会落在根作用域里——
所有生成的注册都在那里——同一个键的生成注册会被跳过，而不是当作重复注册报错：

```dart
final scope = await cobaltTestScope(
  root: const CobaltRoot(),
  overrides: [CobaltOverride<ApiClient>.value(FakeApiClient())],
);
```

`startCobalt(overrides: [...])` 接收同一个列表，`CobaltAppScope(overrides: () => [...])`
接收一个每次启动都会调用的函数，这样重启拿到的不会是上一个图已经关闭的值——
在应用里，这就是风味构建或调试菜单。`.value` 接收一个已经构建好的对象，
`.lazy` 和 `.transient` 接收工厂，`.asyncSingleton`、`.lazyAsync` 和 `.asyncTransient` 接收异步工厂，
`CobaltParamOverride<T, P>` 接收参数化工厂。
eager 单例会被生成为 `registerEagerSingleton`，所以被覆盖的那个根本不会被构建。

覆盖从不静默：观察者会收到 `onRegistrationOverridden`，`overriddenKeys` 会列出被替换的键。
写明类型参数——在列表里 Dart 会把它推断为 `Object`，作用域一创建就会拒绝这样的覆盖。

`.asyncSingleton` 在 `init()` 期间构建，接收 `dependsOn` 和 `dispose`，所以 `@CobaltInit` 类的替身仍会等待它需要的东西。
`.lazyAsync` 只由第一次 `getAsync` 构建，`.asyncTransient` 则由每一次构建：用它们替换使用方以同步 `get` 读取的依赖会让启动失败——
那里请用 `.value` 或 `.asyncSingleton`。

`CobaltScopeWidget`、scoped widget 以及每个持有流程的路由也接受 `overrides`——一个在每次创建其作用域时调用的函数。
在 widget 测试里挂载单个界面并换上替身，用的就是它。它们替换的是这个作用域注册的内容；祖先拥有的键要在祖先上覆盖，
在子作用域里这样做会失败，并指出拥有者。

从子作用域遮蔽仍然可用，但只能影响从子作用域解析的东西：

```dart
final overrides = scope.pushForTest()
  ..registerSingleton<ApiClient>(FakeApiClient());
```

**工厂运行在拥有它自身那条注册的作用域上**，而所有生成的东西都在根上，
所以每个生成的消费者拿到的仍然是真实的 `ApiClient`。`ownerOf<T>()` 会比断言更早告诉你：

```dart
expect(scope.ownerOf<Repository>(), same(scope.root));
```

生成的子作用域在测试里的打开方式和应用里一样，用 `cobalt_test` 的 `openForTest`，测试结束时销毁：

```dart
final session = await app.openForTest(
  SessionScope(user),
  overrides: [CobaltOverride<SessionActivityLog>.value(FakeActivityLog())],
);
```

这些覆盖替换的是 `SessionScope` 注册的东西，所以会话里的每个使用者都会看到它们。

### 仍然需要在运行期检查的东西

完整性检查覆盖的是生成的容器。有两样东西在它之外，值得写个测试：

```dart
await expectGraphResolves(scope);
```

第一是你用 `provides:` 承诺过的任何东西——检查选择了相信你。
第二是你组合进来的任何手写注册（[§6](#6-在生成的根之上做组合)）。

它是终局性的：解析**本身**就是检查，所以跑完之后每个懒汉单例都已构建，销毁顺序也变了。
请把它单独放在一个测试里。参数化注册会以 `unchecked` 的形式被点名列出，而不是被静默跳过——
给它一个样例值就能覆盖到：

```dart
await expectGraphResolves(scope, params: {CobaltKey(Greeting): (name: 'x', loud: false)});
```

### 图的形状

生成器保证图的完整；快照显示的是它形状的变化——一个 `@cobaltTransient` 变成了惰性单例，就是一行变化。
`describeGraph` 列出每个作用域的注册——种类、覆盖、装饰器——而不构建任何东西，`expectGraphSnapshot`
把它与测试旁的文件比较：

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

新增一条注册、改变生命周期或加上装饰器，都会让测试失败并给出 diff，于是这类变化在代码评审时就被看到，
而不是在设备上才被发现。接受它就是重写文件——`COBALT_UPDATE_SNAPSHOTS=1 flutter test` 或 `update: true`——
然后提交。尚不存在的快照同样会让测试失败，而不是被悄悄写出并通过：在 CI 里那样什么也没检查。读写文件需要
文件系统；在 Web 上，请把 `describeGraph(scope)` 与字符串比较。

键可能掩盖它构建的是什么：`ApiClient` 在一个构建里是 `FakeApiClient`，在另一个里是 `LiveApiClient`。只要工厂告知，
快照就会显示出来——`ApiClient — lazySingleton, as LiveApiClient`——并列出作用域接收（adopt）的对象，也就是启动时运行的
引导步骤——`adopted: BindPlatform, ReportCrashes`。每个环境一份快照，评审时就能看出各构建的差别：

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

每个环境一个文件——`test/snapshots/dev.txt`、`prod.txt`——所有环境都检查完才会失败，失败信息会点名每个发生变化的环境。
`examples/notes_app` 保留了四份。

`describeGraphMermaid(scope)` 把同样的事实画成 Mermaid 流程图——作用域是嵌套的子图，注册是方框——放进 `mermaid`
代码块，GitHub 会在 README 或拉取请求里直接渲染。

### 测试替身

```dart
final scope = cobaltTestRoot()
  ..registerLazySingleton<Clock>(FnFactory((_) => FixedClock(DateTime(2026))))
  ..registerSingleton<Config>(const Config())
  ..registerAsyncSingleton<Db>(AsyncFnFactory((_) async => Db()));

await scope.init();
```

对那些不需要整张生成图的测试来说，这些让你不必为每个桩对象写一个工厂类。
异步注册必须在 `init()` **之前**就存在——所以测试替身要放进一个新的根作用域，
而不是一个已经启动的作用域。

`DisposeRecorder` 是用于销毁断言的替身，它的日志是按实例而非共享的：
某个测试结束后才销毁的作用域，无法把记录写进下一个测试。
`CapturingObserver` 收集事件，供你断言这张图做过什么。

### widget 测试

`cobalt_test_flutter` 提供了两个「显而易见的写法恰好是错的」的辅助函数：

```dart
await settle(tester);                    // 不是 pumpAndSettle：它在加载指示器上会一直转下去
final scope = mountedRootScope(tester);  // 应用的图，取自 MaterialApp builder 之下
```

### 在 CI 里让生成代码保持诚实

重新生成，并在有 diff 时失败：

```bash
dart run build_runner build
git diff --exit-code
```

没有这一步，生成产物就会和注解脱节，而在运行期图已经不对之前不会有人发现。

---

## 19. 值得提前知道的坑

每一条都是付出代价才发现的——在这个仓库里，或在它当初为之而写的那些应用里。

- **不提交 `cobalt.g.dart`，或者提交了一份过时的。** 在 CI 里重新生成并比对 diff。
  这是本模式唯一一项实打实的维护义务。
- **同一个包里两个 `@CobaltScopeRoot`。** 这是构建错误，解法是拆成两个包——
  `cobalt_container` 会把整个包聚合成一个根。
- **在泛型类上用 `@CobaltInject` 却没有 `instantiations`。** 会被拒绝：没有人告诉生成器该注册哪些具体实例化。
  请把它们列出来，例如 `@CobaltInject(instantiations: [Cache<Note>, Cache<User>])`，并写全每个类型实参；
  或者给具体子类型加注解。与 `instantiations` 一起用时，`exposeAs` 不写类型实参。
  泛型作为依赖和 `exposeAs` 目标都完全可用。
- **写了 `@injected` 却没有 `with _$ClassName`。** 字段不会被赋值，第一次读取就抛 `LateError`。
  lint 会更早告诉你。
- **用 `provides:` 承诺了却没去注册。** 检查相信了你，于是故障挪到了运行期。
  用 `expectGraphResolves` 覆盖它。
- **在 `testWidgets` 内部构建图。** fake-async，什么都完成不了，超时了还找不到原因。用 `setUp`。
- **在消费者之下做覆盖。** 工厂运行在持有该注册的作用域上。`ownerOf<T>()` 比断言更早告诉你。
- **对作用域持有的 bloc 使用 `BlocProvider(create:)`。** 两个所有者，而 widget 先动手。
  用 `BlocProvider.value`。
- **注册了 `ChangeNotifier` 或 `Cubit` 却没声明它可关闭。** 被构建、被使用、永不关闭，且悄无声息。
  用 `implements Disposable`、`with CobaltBloc` 或 `dispose:`。
- **PATH 里旧版 `dart` 排在前面。** 它出错时既不响亮也不在正确的位置——
  `dart analyze` 会用错误的 analyzer 报出幻觉问题，生成产物也会随格式化器版本而变动。
  在相信一次运行结果之前先看 `dart --version`。

---

## 接下来看什么

- [GUIDE_MANUAL.zh-CN.md](GUIDE_MANUAL.zh-CN.md)——同一套运行时，不带构建步骤，以及什么能和什么组合。
- [docs/OVERVIEW.zh-CN.md](docs/OVERVIEW.zh-CN.md)——Cobalt 是什么，以及每个决定为何是现在这样。
- [MIGRATION.zh-CN.md](MIGRATION.zh-CN.md)——从 `get_it` 和 `injectable` 迁移，包括对不上的部分。
- `examples/codegen_basics` 是最小的生成设置，`examples/notes_app` 是最大的。
  两者都从画廊运行：`cd examples/gallery && flutter run`。
