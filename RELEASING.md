# Releasing

Fifteen packages depend on each other, so the order is not a preference — a package
cannot be published until everything it depends on is already on pub.dev, or
version solving fails.

## Order

```
1. cobalt_annotations          (depends on nothing of ours)
2. cobalt                      (cobalt_annotations)
3. cobalt_analyzer             (cobalt, cobalt_annotations)
   cobalt_flutter              (cobalt)
   cobalt_logger               (cobalt)
   cobalt_logging              (cobalt)
   cobalt_talker               (cobalt)
   cobalt_test                 (cobalt)
   cobalt_bloc                 (cobalt)
4. cobalt_generator            (cobalt, cobalt_analyzer, cobalt_annotations)
   cobalt_lint                 (cobalt_analyzer)
   cobalt_go_router            (cobalt_flutter)
   cobalt_inspector            (cobalt_flutter)
   cobalt_test_flutter         (cobalt_flutter)
5. cobalt_talker_flutter       (cobalt_inspector, cobalt_talker)
```

Steps within a numbered group are independent of each other. Between groups,
wait for the previous group to appear on pub.dev — the index is not instant.

## Before every publish

- [ ] Working copy is under git and clean. Without it `pub publish` ignores
      `.gitignore` and puts `build/` — tens of megabytes — into the archive.
- [ ] `dart pub publish --dry-run` in every package. Expect **0 warnings**
      everywhere except `cobalt_lint`, which reports one for `lib/main.dart`;
      that name is required by the plugin API and `riverpod_lint` carries the
      same warning.
      Expect a *hint* as well, "Non-dev dependencies are overridden in
      pubspec_overrides.yaml", from every package whose siblings come from the
      repository: the overrides are the development setup, never part of the
      archive, and a hint does not change the exit code.
- [ ] Archives are kilobytes, not megabytes, and carry no pictures (1.8.0
      shipped the 2.7 MB tour GIF in `cobalt_flutter` and grew the archive
      from 32 KB to 2.9 MB). Anything larger means the previous two boxes are
      not really ticked.
- [ ] `repository:` and `issue_tracker:` point at a repository that actually
      exists and has the code pushed. They are currently
      `github.com/rutikeyone/cobalt`.
- [ ] CI is green on that repository — **every** job, not only `verify`.
      `forward` on `stable` is the only place fresh dependencies are resolved:
      the lock files on a floor checkout hold analyzer 12 at most, so a
      deprecation that arrives with analyzer 13 is invisible locally. It kept
      `forward` red for three releases unnoticed. `tool/forward.sh` runs the
      same thing on whatever newer Flutter is on PATH. The four `analyzer`
      jobs test the toolchain packages on each row of the table below;
      `tool/matrix.sh <version>` runs one row locally.
- [ ] Translations updated. `README.ru.md`, `README.zh-CN.md`, `README.ko.md`,
      the three translated `docs/OVERVIEW`, `docs/TROUBLESHOOTING`, `docs/RECIPES` and `docs/COMPARISON` pages, the six translated guides, `MIGRATION.ru.md`, `MIGRATION.zh-CN.md` and
      `MIGRATION.ko.md` track the English originals; a test checks that every set exists and links to each
      other and that none is empty, but nothing checks that they still
      say the same thing — so this box is the only thing that does. English is
      authoritative: if a translation is stale, fix it or say so in it.
- [ ] Code in both guides still compiles against the API it describes. It is the
      document a new reader copies from, and the two defects this repository has
      already shipped in prose — `CobaltInspectorScreen` without its required
      `scope:`, `CobaltLoggerSink` called positionally — were both in example
      snippets, which no compiler reads. Check the API of anything you changed
      this release.
- [x] After publishing, drop the `dependency_overrides` from the plugin
      config — but do **not** move `plugins:` into `analysis_options.yaml`
      itself. `cobalt_lint` is enabled from `analysis_options.plugin.yaml`,
      copied over by hand, and that split is permanent, not a scaffold for
      being unpublished. Before publication the analysis server's synthetic
      `plugin_entrypoint` package could not resolve our own path dependencies
      at all; that part is fixed by publishing. What publishing does **not**
      fix is that `plugin_entrypoint` also resolves `analysis_server_plugin`
      at a version the *SDK* chooses, and `analysis_server_plugin` pins the
      analyzer it depends on exactly. `cobalt_lint` deliberately caps
      `analyzer` below 13.0.0 to keep working on Flutter 3.38.9 (see "Flutter
      and Dart versions" below), and an SDK whose bundled
      `analysis_server_plugin` needs an analyzer at or above that — which the
      beta channel already does — makes `dart analyze` crash **before a
      single file is read**, everywhere in the repository, gating the build on
      something that has nothing to do with the code. This was tried once,
      broke CI on beta the same day, and was reverted. Both
      `analysis_options.plugin.yaml` files now carry the plain
      `plugins: cobalt_lint: ^1.0.0` a real consumer would write — publication
      only shortened their content, it did not remove the file.
- [ ] **Shipped strings** translated too, which is a different job from the
      documents above: `packages/cobalt_inspector/l10n/*.arb` and the examples'
      — `gallery`, `notes_app`, `flow_scopes`, `graph_events` and
      `codegen_basics` each carry their own. A test in each package fails when a key is
      missing from a translation, so a *gap* cannot slip through — but a key
      whose English changed while the translations kept the old wording passes
      every check there is. Re-read the diff of `*_en.arb`, then
      `flutter gen-l10n` and commit the output; CI regenerates and fails on any
      difference.

## Versioning

Lockstep: every package carries the same version. A DI framework whose runtime
and generator drift apart produces generation errors nobody can decipher, so the
constraint between them (`^X.Y.0`) is deliberately tight.

Lockstep is the whole policy, including the awkward cases:

- **A breaking change anywhere majors everything.** `cobalt_talker` gets a new
  major even if not one line of it changed. The cost is a meaningless version
  bump; the alternative cost is a user resolving `cobalt 2.x` against
  `cobalt_talker 1.x` and reading a generator error that names neither.
- **A fix in one package still ships as a patch for all fifteen.** Publishing a
  subset is what lets the set drift.
- **The dependency constraint between our own packages stays exact-major**
  (`^X.Y.0`), never `>=X <Z`. Widening it is the same trap in slower motion.
- **Narrower still where the API is not stable.** `^X.Y.0` holds between
  stable APIs. A package that reads what is not API — `cobalt_generator` and
  `cobalt_lint` on `cobalt_analyzer`, `cobalt_analyzer` on the files of
  `cobalt` it exports (`src/graph/layered_levels.dart` and
  `src/graph/topological_sort.dart`) — will take one minor,
  `>=X.Y.0 <X.(Y+1).0`, from 2.0 on: what it reads may change in a minor, so
  a wider constraint lets pub pair versions that do not compile together.
  Until then, through 1.x, those two files of `cobalt` are not moved or
  renamed: `cobalt_analyzer` 1.10 next to a later `cobalt` 1.x would not
  compile.

Through the 0.x releases, `0.x` majors meant `0.x` — a breaking change bumped
the minor, so `^0.1.0` already refused `0.2.0`. Since 1.0.0 the rule above
applies as written.

A test enforces the mechanical half of this: every package declares the same
version, every changelog heads with the version its own pubspec declares, and
every `cobalt*` constraint, dev dependencies included, is of that same major.
Bumping a release is fifteen identical edits, and the one you miss is not
visible in a diff you are scrolling past, so `python3 tool/version.py X.Y.Z`
makes them: the fifteen `version:` lines, a `## X.Y.Z` heading in every
changelog that lacks one (the entry under it is still written by hand), and
`cobalt_generator`'s `cobalt: ^X.Y.Z`. On a new major it also moves every
internal `^A.…` constraint to `^X.Y.Z` — for a pre-release such as
`2.0.0-dev.1` that is `^2.0.0-dev.1`, because `^2.0.0` does not accept it.
Within a major it moves only the internal constraints that name a pre-release,
so `2.0.0` after `2.0.0-dev.1` gets `^2.0.0` back, while `1.11.0` after
`1.11.0-dev.1` leaves `^1.5.0` as it is. On a new major it also lists the `cobalt*` constraints in documents and examples that still name
`^A.`, which it leaves to you.

### What breaks

Semver, with three decisions about the cases semver leaves open. The Compatibility section of
`docs/OVERVIEW.md` states them for users; this is the table they come from.

| Public type | Users… | Kind of class | Adding a member | Also minor |
|---|---|---|---|---|
| `CobaltScope`, `CobaltKey`, `CobaltApplication`, `CobaltRegistrationInfo`, `CobaltHookInfo`, records | use | `final` | minor | new optional parameter |
| errors: `CobaltError` and every error it has, in each package | catch | `CobaltError` `base`, the rest `final` | minor | new optional parameter |
| `CobaltResolver` | use | `abstract base` — only `CobaltScope` | minor | — |
| `CobaltObserver`, `CobaltRecordingObserver`, `CobaltHook` | extend | `abstract base` | minor, with an empty body | — |
| factories, `CobaltDecorator`, `CobaltScopeBuilder`, `CobaltBootstrapStep`, `CobaltLogSink`, `CobaltErrorSink`, `Disposable`, `AsyncDisposable`, `AsyncInitializable`, `CobaltInjectable` | implement | `interface` | **major** | — |
| `CobaltOverride` and its subtypes | construct | `interface` / `final` | major | new named constructor |
| `CobaltRegistrationKind`, `CobaltEventKind`, `CobaltDisposeStage`, `CobaltLogLevel`, `CobaltScopeState` | read | `enum` | **minor** — a new value | new getter |
| `CobaltScope.debugResolve*` members | read | `@experimental`, `@Deprecated` since 1.10 in favour of `resolveKey*` | anything, not covered; removed in 2.0 | - |
| deprecated members: read-only `CobaltScope.debug*` (`debugKindOf`, `debugDescribeTree` and the rest), `registerFactory`, `registerAsyncFactory`, `cobaltShellRoute`, and what is public without being meant for applications (`layeredTopologicalSort`, `CobaltScopedChild`, the inspector's internal widgets and the rest) | use | `@Deprecated` | removed in 2.0, kept unchanged until then | - |
| everything in `cobalt_analyzer` | the generator and the lint plugin | internal package | anything — not covered | — |

A new enum value breaks an exhaustive `switch` in user code; it is minor anyway, because the
alternative freezes the set of registration kinds for a whole major, and `CobaltRegistrationKind`
carries getters that answer every question the repository itself had. `CobaltEventKind` has none,
and the inspector sorts events into its own families with a `switch` over it.

So a `switch` in this repository over an enum that can grow — the inspector's families and level
colours, the level mapping in `cobalt_logging` and `cobalt_logger` — ends in `_`: one group of values
goes to it instead of being listed, so there is no `unreachable_switch_case` today and a value added
later still compiles. An application can resolve a newer `cobalt` next to an older companion
package, so lockstep releases do not make an exhaustive `switch` safe.

`tool/api.sh` — the `api` job in CI — runs `dart_apitool` against the newest stable, not retracted
release of the checkout's major on pub.dev (against `latest` while that major has none, as for a
first `2.0.0-dev.1`), so a 1.x patch made after 2.0 is compared with 1.x. It names each change
breaking or not, and it is a gate: a breaking change fails the job unless the checkout's
version is a major step past the published one. So a breaking change reaches `main` only as part of
a major release. When the job fails, there are three ways out, in the order to try them: make the
change non-breaking (a new optional parameter, a new member with a default); if what changed is not
meant to be stable API, mark it `@experimental` — the tool treats changes there as non-breaking, and
the overview says such members may change in a minor release; or ship it in a major. `cobalt_analyzer`
is reported and never gated, being internal.

It is still a second pair of eyes, not the authority: it did not flag `CobaltResolver` turning from
an interface into a base class. The changelog's **Breaking** list is written by hand.

That gap is covered separately. `tool/class_modifiers.txt` lists every public type, once, under the
package that declares it, with its kind and modifiers; `python3 tool/modifiers.py` rewrites it and
CI's `--check` fails while it is stale. So a changed modifier is always a changed line in the diff,
and the table above says what it costs: `interface` → `base` breaks every `implements`, anything →
`final` breaks every `extends`, and a new `sealed` or a dropped one changes what a `switch` must
cover.

## Flutter and Dart versions

One floor: Dart `^3.10.0` for all fifteen, and Flutter `>=3.38.0` for the five
that need Flutter. The compatibility stand and every example say the same.

It was two floors until 2026-09-04, and what collapsed it is worth keeping,
because the binding constraint is not the one the pubspec names.

**`meta` decides, not the SDK.** Flutter 3.38 pins `meta 1.17.0`; analyzer
10.0.2 wants `^1.18.0`. So a Flutter application on 3.38 cannot resolve an
analyzer newer than 10.0.1 no matter what its SDK constraint says, and no
matter what ours says. A pure-Dart consumer is not bound by that and takes
12.1.0. 13.0.0 is out of reach for both: it needs `_fe_analyzer_shared 100`,
which needs Dart 3.11.

**And every package that reads the analyzer pins it exactly** —
`analysis_server_plugin`, `analyzer_plugin`, `analyzer_testing`, `dart_style`
all do. So the constraint does not permit a span, it selects a row:

| where | analyzer | analyzer_plugin | analysis_server_plugin | analyzer_testing | dart_style |
|---|---|---|---|---|---|
| Flutter 3.38 | 10.0.1 | 0.14.1 | 0.3.7 | 0.1.9 | 3.1.7 |
| newer, until something else needs analyzer 13 | 12.1.0 | 0.14.8 | 0.3.14 | 0.2.5 | 3.1.8 |
| Flutter 3.49's `test`, `build` 4.0.8+ or 5, current `freezed` | 13.x – 14.x | 0.14.9 – 0.14.17 | 0.3.15 – 0.3.23 | 0.2.6 – 0.4.2 | 3.1.9 – 3.1.13 |

The three toolchain packages therefore declare `analyzer: ">=10.0.1 <15.0.0"`,
and `cobalt_generator` declares `dart_style: ">=3.1.7 <3.2.0"`. The range was
capped below 13 for one release, 0.2.0, and that cap was the mistake this table
exists to prevent repeating: Flutter 3.49's `flutter_test` pins `test_api
0.7.14`, the `test` releases that accept it require analyzer 13, and the
workspace stopped resolving on beta. A new analyzer major is admitted by a
patch release of all fifteen once the matrix below passes on it.

Things that were measured rather than assumed:

- **Every row emits identical bytes for generated code.** The generator formats
  at a fixed language version, 3.10, not at `DartFormatter.latestLanguageVersion`,
  which moves with each `dart_style` release and gates its style changes. On
  3.1.7, 3.1.8 and 3.1.13 the output was already identical, because their
  latest language versions agree; the fixed version is what keeps the next
  formatter release from changing that. The floor job regenerates on 3.38.9 and
  diffs against what is committed on the two older rows — the stand for 12.1.0,
  and `codegen_basics`, a Flutter package held to `meta 1.17.0`, for 10.0.1 —
  and the `beta` job diffs the same files on the newest. Only `*.g.dart` is
  compared: `flutter gen-l10n` formats its output with the `dart_style` the
  *package* resolves, and differs by a blank line between rows, which is
  Flutter's generator disagreeing with itself.
- **Only `cobalt_lint` ever touched an analyzer-version-specific API**, in
  `registration_index.dart`. Analyzer 13 removed `NamedExpression`,
  `DefaultFormalParameter` and `NormalFormalParameter`, and changed
  `ArgumentList.arguments` from `Expression` to `Argument`, so no source that
  names them compiles on both sides. The index reads what both sides share
  instead — `childEntities`, tokens and `FormalParameter.metadata`. The rule
  API is identical across the range, `cobalt_analyzer` reads only the element
  model, and `cobalt_generator` does not import the analyzer at all.

`tool/matrix.sh <version>` checks one row: it copies the three toolchain
packages out of the repository, sets their `analyzer` constraint to that exact
version and runs their tests. The constraint, not `dependency_overrides`, has
to choose the version, or pub keeps whatever `analysis_server_plugin` and
`dart_style` another row had and the result says nothing — an override-based
run of the 13.3.0 row tested `analysis_server_plugin` 0.3.23, where a consumer
gets 0.3.18. CI's `analyzer` job runs all four rows. To admit a new analyzer,
add its row to the `case` in `tool/matrix.sh` and to that job.

**The repository is developed on the floor.** It is not a pub workspace, because
a workspace is one resolution and this one cannot exist on 3.38: `flutter_test`
there pins `test_api 0.7.7`, capping the `test` runner at 1.26.3 and `analyzer`
below 9, while `cobalt_analyzer` needs 10.0.1. Consumers never meet that; we
would, because our analyzer packages and the test runner would share a
resolution. So every member resolves on its own, and takes its siblings from a
`pubspec_overrides.yaml` written by `tool/overrides.py` — the transitive closure
of the local packages it names, dev dependencies included. The root keeps a
one-line pubspec only so the shared `analysis_options.yaml` can resolve
`package:lints`.

Both floor rows of the analyzer range are exercised by development itself —
`codegen_basics` is a Flutter package with the generator, so it lands on
10.0.1, while the pure-Dart members land on 12.1.0.

CI's `verify` job runs everything pinned to Flutter 3.38.9; the `forward` job
repeats resolution, analysis, tests and the generated-code diff on `stable` and
`beta`, so an upcoming Flutter change is found before release. It also runs
weekly on a schedule: a new analyzer or go_router on pub.dev can break the
build with no commit here.

`cobalt_inspector` and `cobalt_talker_flutter` import `package:flutter/material.dart` too, and they
ship: their own `analysis_options.yaml`, a copy of the root one with `deprecated_member_use: ignore`,
keeps that deprecation from counting against them on pub.dev. It silences every deprecation in those
two packages, here and in `forward`, so a new one there is found by reading the code, not by CI.

One thing `forward` deliberately lets through. Flutter 3.47 deprecates `package:flutter/material.dart`,
`cupertino.dart` and the global localizations in favour of the `material_ui` and `cupertino_ui`
packages, which need Flutter 3.47 or newer, so the examples on the 3.38.9 floor cannot move. Its
analysis runs through `tool/analyze_forward.sh`, which drops exactly those `deprecated_member_use`
infos, the ones whose message points at `package:material_ui/` or `package:cupertino_ui/`, says how
many it dropped, and fails on everything else, other deprecations included. The move itself belongs
with raising the floor, in a major release.

Raising a floor later is a breaking change; lowering one is not. That asymmetry
is why this was settled before the first publish rather than after.

## Publishing (automated, from a tag)

`.github/workflows/publish.yml` publishes all fifteen packages when a `vX.Y.Z` tag is
pushed. Its first job, `gate`, runs `tool/release_gate.sh` before the `pub.dev` environment asks
for approval: the tagged commit has to be on `origin/main` or `origin/1.x`, and the `ci` run that a
push of that commit started has to be green; a run still going is waited for, up to 30 minutes. A
red or missing run, or a commit on neither branch, stops the release with nothing to approve.
`ci` runs on pushes to `main` and to `1.x`, but only the commit at the head of a push gets a
run, so the tag goes on such a commit, normally the merge commit. The `publish` job then checks the tag equals every pubspec version, and runs
`dart pub publish --force` group by group in the order above, waiting for each group to appear
on pub.dev and keeping at least 40 s between any two publishes. Versions already on pub.dev are skipped, so a failed run
is simply re-run.

Once every package is published, a second job creates the GitHub release on the tag, titled
`Cobalt X.Y.Z`. Its body is built by `tool/release_notes.py X.Y.Z` from each package's
`## X.Y.Z` CHANGELOG entry; packages with the same entry share one section, so the "no code
changes" lines collapse into one. A version with a `-` suffix is marked as a pre-release. A
version whose major is below that of the repository's latest GitHub release — a 1.x patch after
2.0.0 — is created with `--latest=false`, so it does not take the "Latest" mark from the newer
major. If the release already exists, the job skips it, so a re-run is safe.

- Every package must have the `## X.Y.Z` entry: the publish job checks this before
  publishing anything, so a missing entry stops the run while the tag can still be moved.
  Run `python3 tool/release_notes.py X.Y.Z` before tagging to see the release text.

- Auth is pub.dev automated publishing (GitHub OIDC) — there is no token anywhere. Each
  package's pub.dev admin page has: repository `rutikeyone/cobalt`, tag pattern `v{{version}}`,
  required environment `pub.dev`.
- The `pub.dev` environment in the GitHub repository settings has the maintainer as required
  reviewer: pushing the tag only *queues* the release; nothing is published until the run is
  approved in GitHub. Agents may push the tag; approving is the maintainer's decision.
- GitHub runs the workflow file **from the tagged commit**, so the tag must point at a commit
  that contains `publish.yml`.
- The tag is created before publishing now, not after — the rules below about the tag still
  hold: it may be moved only until the run is approved.
- One-off exception, 0.5.0: `cobalt_annotations 0.5.0` was published by hand from the
  commit tagged `v0.5.0` (b9838a1) before `publish.yml` existed. The tag was then moved to the
  commit that adds `publish.yml` — that commit changes only `.github/` and this file, so every
  package archive is byte-for-byte the same as from b9838a1. Moving a tag after a publish is
  otherwise still forbidden.

## Screenshots

The six images under `assets/screenshots/` are the gallery on an iPhone 16 Pro,
in English, dark appearance, 552×1200. When a release changes a screen one of
them shows, retake it with `tool/screenshots.sh`. The script drives the
Simulator through `mac-sim`, a helper that is not part of this repository and
reaches the Mac over ssh, so it runs only where `mac-sim` is installed, from a
checkout under `/workspace/ai/projects/`: it strips that prefix from the
working directory to name the paths it hands to `mac-sim`. The Mac needs Remote
Login on in its sharing settings:

```
tool/screenshots.sh              # all six
tool/screenshots.sh flow env     # just those
```

Nothing in the script can tap the Simulator, so the gallery stages each screen itself. A shot is a
named entry in `examples/gallery/lib/app/shots.dart` that also sets up what the
picture needs — a session open in the inspector, two orders walked through the
flow. `integration_test/screenshots_test.dart` opens them one by one on the
Simulator, in a fresh app each, and announces each once it is on screen; the
script takes the picture then. The same shots open from a link,
`cobaltgallery:///shot/<name>`, which is handy by hand — but not from the
script, because iOS asks "Open in Gallery?" first and nothing can answer it.

A new screenshot is a new entry in `shots.dart` and a line in
`test/shots_test.dart`, which checks each shot lands on the screen it names.
Look at every image before committing it: the test proves the screen, not the
picture.

The Mac builds with its own Flutter, which may be newer than 3.38.9: fine for a
picture, and the reason a screenshot is never evidence that the floor works.

The pictures are for the READMEs, which link to them on GitHub. No package
lists `screenshots:` in its `pubspec.yaml`: pub.dev turns the first one into
the thumbnail in search, where neither a phone screenshot (1.8.0) nor an icon
(1.9.0) reads, and since 1.9.2 `registered_packages_test` fails when a package
lists pictures again.

## Performance numbers

The table under **Performance** in the four `docs/OVERVIEW` pages is a measurement, and goes stale like one.
Retake it when a release changes how a scope resolves, builds or starts — not for every release:

```bash
cd benchmark
dart --version
dart compile exe bin/main.dart -o /tmp/cobalt_benchmark && /tmp/cobalt_benchmark
```

Three runs, the median of each cell. AOT only: `dart run` is the JIT, whose numbers depend on how far
it has warmed up. The architecture and Dart version in the paragraph above the table are copied from
what `dart --version` prints on the machine that ran it, not written from memory. Until 1.0 the
Mac's SDK was an x64 build and the numbers carried a Rosetta caveat; since 1.0 it is native arm64,
and should that ever change, `dart --version` says so and the paragraph has to follow.

## The tag

**The tag is what publishes**, so it goes on the commit the archives are built
from, before they exist: the head of a push to `main` or `1.x`, normally the
merge commit, as "Publishing" above says.

```bash
git tag -a vX.Y.Z -m 'Cobalt X.Y.Z'
git push origin vX.Y.Z
```

Without it nothing in git says which source is on pub.dev. An archive carries
no commit, so a bug reported against a published version can only be traced by
guessing at dates — and the version itself cannot help, because lockstep means
fifteen packages share one number and the repository has one history for all
of them. The tag is the only join between them.

One tag for the release, not fifteen: they are published together and carry the
same version, so a tag each would say the same thing fifteen times and go stale
the first time one of them is republished on its own.

**A tag can be moved right up until the run is approved, and not one commit
after.** Before that it points at a candidate nobody can have; after it, it is
the only claim about which source a downloaded archive was built from, and
moving it makes that claim quietly false for everyone who already has the
package. If the tagged commit turns out to be the wrong one after publishing,
the answer is another version, not another tag.

The GitHub release on that tag is created by the Publish workflow from the
CHANGELOG entries — see "Publishing" above.

## After publishing

`cobalt_lint` becomes installable the normal way — just the `plugins:` entry.
Until then the analysis server cannot find it, because it resolves plugins from
pub.dev rather than from the consumer's pubspec, which is why
`compat/external_consumer/analysis_options.yaml` names local paths. Drop that
block once the packages are live, and the stand starts proving the real
installation path too.

## Major

A major is for a change the table in "What breaks" says cannot ship in a minor. What it removes is
already deprecated in a 1.x minor, with its replacement named in the message, so users can move
before it lands. [MIGRATION.md](MIGRATION.md#from-1x-to-20) is what they read; this is what the
release takes.

### The `1.x` branch

Before the first breaking commit reaches `main`, branch `1.x` from the last 1.x tag:

```bash
git branch 1.x vX.Y.Z
git push origin 1.x
```

If `1.x` already exists, left over from a patch of an older minor (below), that command fails, and
the branch is not rewritten either. Every fix and changelog entry of that patch is in `main` by
then, since a fix is made on each branch. Bring `1.x` up to the last 1.x tag through a pull
request into `1.x`, from a branch that starts at the tag and keeps its tree:

```bash
git switch -c 1.x-to-vX.Y.Z vX.Y.Z
git merge -s ours origin/1.x
git diff vX.Y.Z
```

The last command prints nothing. If it prints anything, a fix of the old patch never reached
`main`: bring it there first and start again. Once the pull request is merged, `1.x` holds exactly
the last 1.x release.

From then on `main` is 2.x, and `1.x` gets the fixes 1.x users still need. `ci` runs on pushes to
both, and the `gate` job accepts a tag on either.

A branch made from a tag older than 1.10.0, the first release with the gate, does not have what
"Publishing" relies on. Its first commit brings these from `main`, or a tag on it publishes without
those guarantees:

- `.github/workflows/ci.yml`, which runs on pushes to `1.x`;
- `.github/workflows/publish.yml`, with the `gate` job and `--latest=false`;
- `tool/release_gate.sh`, which the `gate` job runs;
- `tool/api.sh`, which compares with the newest release of the checkout's major, not with `latest`.

`1.x` can also be opened before a major, for a patch of the previous minor while `main` already
carries the next one (1.9.4 while `main` is 1.10.0): the `gate` job accepts a tag only on `main` or
`1.x`. That works only until the next minor is published. After it, `tool/api.sh` compares the
older patch with the newest release of the major, so 1.9.4 against 1.10.0 reports everything 1.10
added as removed and fails, and `publish.yml` gives the "Latest" mark to the older patch, because it
compares majors only. A fix that comes after the next minor is published ships as a patch of that
minor, `X.(Y+1).Z`, from `main`.

### `2.0.0-dev.N` in `main`

The first commit of 2.0 in `main`, before any breaking one, is the version:

```bash
python3 tool/version.py 2.0.0-dev.1
```

It sets the fifteen versions, adds the `## 2.0.0-dev.1` headings, moves every internal `^1.…`
constraint to `^2.0.0-dev.1` (`^2.0.0` does not accept a pre-release), and lists the `cobalt*`
constraints in documents and examples that still name `^1.`, which you fix by hand. Only after this
can a breaking change pass the `api` job: it fails a breaking change unless the version is a major
step past the published one. Each later pre-release is `tool/version.py 2.0.0-dev.N` again.

### Publishing a pre-release

A pre-release goes out exactly like any release: tag `v2.0.0-dev.N` on `main`, approve the run. On
pub.dev it reaches nobody on `^1.x`, so it is the safe place to find out that the release itself
works before the step that cannot be undone. After `2.0.0-dev.1`, check each guard against what
happened:

1. **Lockstep** (`registered_packages_test`): every `cobalt*` constraint, dev dependencies
   included, is of the major of its own package. A forgotten `^1.x` fails it before the tag.
2. **The `api` job**: with no stable 2.x on pub.dev it compares with `latest`, and reports the
   breaking changes without failing on them. On `1.x` it compares with the newest 1.x release.
3. **`tool/api.sh` and the network**: a 404 means "not published yet"; any other failure stops
   the job.
4. **The `gate` job**: the tagged commit is on `origin/main`, and its `ci` push run is green.
5. **The package lists** (`registered_packages_test`): `PUBLISH_ORDER` in `publish.yml` matches
   "Order" above, and the lists in `tool/coverage.sh` and `tool/matrix.sh` match the packages. A
   major that adds or removes a package changes all of them in one commit.

Then confirm on pub.dev that all fifteen show `2.0.0-dev.N`, and on GitHub that its release is
marked as a pre-release and the newest 1.x release keeps the "Latest" mark.

### `2.0.0`

```bash
python3 tool/version.py 2.0.0
```

Within a major it moves only the constraints that name a pre-release, so every `^2.0.0-dev.N`
becomes `^2.0.0`. That is too wide for the packages that read what is not API (see "Versioning"):
from 2.0 on, `cobalt_generator` and `cobalt_lint` take one minor of `cobalt_analyzer`, and
`cobalt_analyzer` one minor of `cobalt`, as `>=2.0.0 <2.1.0`. Today `tool/version.py` and the
lockstep test read only the `^N.` form, so first teach both the `>=X.Y.0 <X.(Y+1).0` form, then
narrow those constraints, then run the script. The **Breaking** list of each changelog is written by hand. The changelog of
`2.0.0` and the README say how long 1.x is supported, as below, and `MIGRATION.md` loses its "not
released yet" note. Then tag `v2.0.0` on `main`.

### Supporting 1.x

For six months after `2.0.0`, `1.x` gets fixes for serious bugs, and no new features. A fix there is
a pull request into `1.x` that already carries `python3 tool/version.py 1.X.Y` and the changelog
entry, and a tag on its merge commit, the head of that push. The `api` job compares it with the newest 1.x release, and the GitHub release is
created with `--latest=false`, so it does not take the "Latest" mark from 2.x. A fix needed on both
branches is made on each, not by merging one branch into the other.

## What `pana` can and cannot tell you before the first publish

`pana` resolves against pub.dev and strips `dependency_overrides`, so it scores a package only once
everything it depends on is published. Before the first release that means exactly one package can
be measured — `cobalt_annotations`, whose only dependency is `meta` — and each later one becomes
measurable as the one below it lands. Run it as you go rather than saving it for the end:

```bash
dart pub global activate pana
(cd packages/cobalt_annotations && dart pub global run pana --no-warning .)
```

Measured 2026-09-01: `cobalt_annotations` scores **160/160**, with all six platforms detected and
`is:wasm-ready`, without declaring a `platforms:` key. Two things follow, and both save work:
declaring platforms by hand buys nothing here and can only contradict what the analysis finds; and
the documentation criterion is *20% or more* of the public API, not all of it, so chasing complete
dartdoc coverage is a matter of taste rather than of score.

## Lower bounds

`pana` also checks that a package resolves and analyses at the bottom of its own constraints.
That one is runnable locally, member by member:

```bash
for m in $(./tool/members.sh); do (cd $m && flutter pub downgrade); done
dart analyze --fatal-infos .
./tool/get.sh && for m in $(./tool/members.sh); do (cd $m && flutter pub upgrade); done
```

Measured 2026-09-01: clean, with 92 packages moved — including `bloc` at its floor of 9.0.0, which
`cobalt_bloc` is the only thing to constrain and which nothing had resolved before.

Restore with `pub upgrade`, never `pub get`: `get` honours the existing lockfile and leaves
`frontend_server_client` downgraded, and that version invokes a `frontend_server.dart.snapshot` Dart
3.10 does not ship. The symptom is not an error — `dart analyze` stays green while every test file
silently fails to load.

That same downgraded package is why the test *runner* cannot run at the lower bounds at all. It is a
transitive dev dependency nothing here declares, invisible to consumers, who never run these tests —
so `dart analyze` is the whole of the check, and it is also the whole of what `pana` scores.

## `cobalt` dev-depends on `cobalt_test`

Its own tests use the helpers, which looks like a cycle and is not: dev dependencies are not
transitive, so nothing a consumer resolves is affected, and `pub publish --dry-run` is clean. The
publication order below is unchanged — `cobalt` goes out before `cobalt_test`, and the dev dependency
plays no part in that.
