# CLAUDE.md

Calls Java from Free Pascal and Delphi in-process through JNI. A generator turns Java classes into
reference-counted Object Pascal interface wrappers. README.md is the user documentation; this
file covers what you need to know to work on the code.

## Build and test

```bash
FPC=~/Software/fpcupdeluxe/fpc/bin/x86_64-linux/fpc.sh ./build.sh          # mvn verify + Pascal tests
FPC=~/Software/fpcupdeluxe/fpc/bin/x86_64-linux/fpc.sh ./build.sh clean    # mvn clean verify
mvn -B verify                                                              # Java modules only (no FPC)
```

- `build.sh` puts extra arguments *before* `verify`, so `./build.sh clean` means `mvn clean verify`.
- The FPC here is 3.2.2 from fpcupdeluxe, not on the PATH. JDK 25 (sdkman); the generator targets
  Java 17 (`maven.compiler.release`).
- Pascal tests run only when `-Dfpc.executable` is set (profile `pascal-tests` in `tests/pom.xml`).
  They run `TestBindings` twice, against the single-unit `JDemo` and the per-package `JDemo`
  (`-dUNIT_PER_PACKAGE`), with `--checkjni`. Every test must pass in both layouts; the output
  ends with `ALL TESTS PASSED`.
- Windows machine: Delphi 11 (`dcc64`/`dcc32` on the PATH), JDK 25 in `C:\Software`, FPC 3.2.4
  (x86_64-win64 only): `-Dfpc.executable=C:\fpcupdeluxe\fpc\bin\x86_64-win64\fpc.exe`.
  `mvn -B verify -Ddcc.executable=dcc64` (profile `delphi-tests`) does the same with Delphi,
  output in `tests/target/delphi/{single,per-package}`; it also runs `TestCom` (single layout) and `TestComEarly` (both).
  Both profiles can run in one build. `-Dcom.scripts` (profile `com-script-tests`) also runs
  `tests/src/test/script/RunComScripts.ps1`: registers the COM server DLL for the current user,
  runs the .vbs/.js/.ps1 tests, always unregisters. Never leave it registered. Delphi source files
  without a BOM are read as ANSI: use `#$xxxx` for non-ASCII characters in string literals.
- 32-bit: `-Djvm32.home=<32-bit JDK/JRE 17..23>` (profile `delphi32-tests`, `RunDelphi32.ps1`, dcc32,
  output `tests/target/delphi32`; with `-Dcom.scripts` also the scripts via the 32-bit hosts). On
  this machine a 32-bit Temurin 17 JRE comes with another product:
  `C:\Program Files (x86)\Sparx Enterprise Architect MIM Add-In 32-bits\java\openjdk-17-32bits`
  (use it read-only). JVM crashes write `hs_err_pid*.log` into the working directory: delete them.
  In PowerShell, quote `-D` arguments (`"-Ddcc.executable=dcc64"`): unquoted, they're split at the dot.
- Quick generator iteration: `mvn -q -B install -pl generator -Dmaven.install.skip=true`, then
  `java -jar generator/target/pascal-java-bridge-generator-0.1.0-SNAPSHOT.jar --unit X --out <dir> --with-runtime ...`
  and compile with `fpc.sh -vwn -Sew -FU<dir> -Fu<dir>`. Keep scratch output out of the repo.
  Build `-pl handler,generator` with `clean`: a `handler/target/classes` compiled by Eclipse (ECJ)
  rewrites the committed `.inc` files (restore them with `git checkout` if that happens).
- Don't run `mvn install` into `~/.m2` unless asked.

## Layout

- `runtime/JavaBridge.pas`: the runtime unit. Plain Pascal for FPC and Delphi (`{$MODE DELPHI}`,
  `{$IFDEF FPC}`/`MSWINDOWS`). Exported names use the prefixes `Jr*`, `TJava*`, `IJava*`,
  `EJava*`, `Java*`, `jk*`. Don't add exports outside these prefixes: the generator reserves them.
- `runtime/JavaBridgeHandler.inc`: **generated** by the `handler` module (`HandlerIncludeWriter`)
  from the compiled `PascalInvocationHandler` bytecode. It is committed and only rewritten when
  its content changes. If it shows up as modified without handler changes, Eclipse (ECJ) probably
  compiled `handler/target/classes`; `mvn clean` restores it.
- `runtime/JavaBridgeCom.pas` (Delphi/Windows only, used by `--com` output, not by the plain
  wrappers): late-bound `IDispatch` over Java objects (`TJavaDispatch`), the entry object
  `JavaComJVM` and `Implement` callbacks (by name; typed ones through `JavaComImplementTyped`,
  with the same owner-thread rule and deferred release). `runtime/JavaBridgeDynamic.inc` is generated the same way from
  `pascaljavabridge.dynamic.DynamicInvoker` (writer args: `<classes> <inc> <pkg-dir> DYNAMIC <src>`),
  defined through `JrDefineClass`. Its `{$IF DYNAMIC_CLASS_COUNT <> 3}` guard must follow the
  number of (nested) classes. Both are in `RUNTIME_FILES`, so `--with-runtime` copies them.
- `handler/`: `pascaljavabridge.internal.PascalInvocationHandler` (Proxy-based callbacks; natives
  `invoke0`/`release0` are registered from Pascal; Cleaner releases the Pascal object), and
  `pascaljavabridge.dynamic.DynamicInvoker` (member lookup by name, run-time overload choice,
  value conversion for COM). It uses `MethodHandles.publicLookup()` with the accessible
  reference class (so public methods of non-public classes work) and `asFixedArity()` (it packs
  varargs itself).
- `runtime/JavaBridgeAuto.pas` (Delphi only): `TJavaTypeLibBuilder` (type library from a
  description, through `ICreateTypeLib2`: in memory or as .tlb), `TJavaAutoObject` (base of the
  generated automation classes: `IDispatch` via `DispInvoke` on the vtable half of the dual
  interface, `SafeCallException` -> `IErrorInfo`), array/char helpers, and the COM server helpers
  (`JavaComClassObject`, `JavaComRegisterServer`). ICreateTypeLib2 gotchas: `SetTypeFlags(FDUAL)`
  only after `AddImplType`; `SetFuncAndParamNames` wants a name for the retval too; never pass an
  interface variable as both `Self` and `out` argument (Delphi clears the `out` first).
- `generator/`: `pascaljavabridge.BindingGenerator` (~1,500 lines). It is both the CLI (`main`)
  and the API (`Options`, `generate`) the Maven plugin uses. The jar bundles the runtime files as
  resources (`pascaljavabridge/runtime/`). Maven artifacts: `Options.wrapJars` (wrap every
  public class of these jars), `libJars` + `libDirectory` (`copyLibJars`: copy when changed,
  `<unit>.classpath`, remove only jars a previous list named) and the generated
  `<unit>ClassPath(Dir)` (claimed last in `assignNames`; nothing changes without lib jars).
  `MavenJars` (no resolver types) names the jars and fills the options for both callers.
  `ArtifactResolver` (CLI `--artifact`) uses Maven Resolver 1.9 (`maven-resolver-supplier`),
  shaded and relocated to `pascaljavabridge.shaded.*` in the jar; the dependencies are `optional`
  so the plugin doesn't get them. Its session needs `setSystemProperties` (POM profiles activate
  on `java.version`) and a strict `ArtifactDescriptorPolicy`: the default silently drops all
  dependencies of an artifact whose POM fails to build. The plugin resolves `<artifacts>` with
  Maven's injected `RepositorySystem` (resolver API only: core doesn't export resolver-util). `ComGenerator` (same package) writes the `--com`
  output from BindingGenerator's model (after `assignNames`): its own `Scope` (outer = the global
  one), a COM `Table` per interface chain (unique names, `claimProperty` also claims
  `Get_`/`Set_`, DISPIDs), `C_n` implementing methods mapped by resolution clauses. The Delphi
  interface order must equal the `AddFunc` order (vtable). Only ONE DISPID 0 per inheritance
  chain (LayOut: "Duplicate ID in inheritance hierarchy"): it is the hidden `_Default` of the root
  `IJObjectDisp` (optional key: `VARIANT?`; no key toString, a key Item via `JavaComDefault`).
  Collection/Map types add `Count` and indexed `Item` (ordinary DISPIDs); indexed properties are
  declared `property X[p0: ...]`, `default;` when DISPID 0. Value types (Date, Decimal/Currency,
  `Byte()`, 2-D arrays) are converted by `DynamicInvoker` (`oleDate`/`fromOleDate`,
  `decimalParts`/`fromDecimal`/`fromCurrency`, `cost`/`convert` rules, `convertTo`) for both
  bindings. `argIn` converts unwrapped declared types with `JavaComFromVariantAs(v, '<Class.forName
  name>')` and object arrays with `JavaComVarToObjectArray` (names via `uniStr`: `#$xxxx` for
  non-ASCII). VBScript/JScript have no Decimal (nor I8): `ToVariant(Obj, Late)`, where late
  binding (`LateToVariant`: TJavaDispatch results, Item, its enumerator, script callbacks) gives a
  BigDecimal a Double holds exactly as Double; `JavaToVariant` (early binding) always Decimal.
  Delphi late-bound test calls pass dates as `VarFromDateTime(...)`: Delphi itself
  passed a `TDateTime` expression argument as 0 on a process's first call. `demo.Values` tests these. With `--unit-per-package` it is still
  one COM unit and one type library; its `uses` adds every package unit (names are global).
  Callback types also get `IJFooCallbackDisp` (only the abstract methods, parent `IDispatch`) and
  `ComDispatch_Foo`; `Implement` uses them when the object supports the interface. The COM unit
  has its own class slots (`G<unit>ComClasses`, for `Object[]` results): don't call
  `g.argToJava` for object arrays, it would allocate slots in the Pascal unit's model.
  A type library keeps one spelling per name (case-insensitive, first one wins).
  Wrapped results go through `wrapInto`: `ComWrap_Foo` (most specific subtype in the dual chain,
  by `IsInstance`) when Foo has such subtypes; constructor and `Implement` results use `wrapExact`.
  `assignExtras`: an Auto class also implements the dual interfaces of its class's other wrapped
  Java interfaces (all listed: Delphi QI only finds listed ones), with new `C_n` methods calling
  through a cached `As_n` wrapper and `X_n_*` IDispatch methods (own type info, unknown names
  fall back to the object's interface with DISPID + `$01000000`). `subtypes` uses `implemented`.
  `RunComScripts.ps1` needs "ALL TESTS PASSED" in a script's output: cscript exits 0 on errors.
- `-Dcom.vba` (with `-Dcom.scripts`): `TestVba.ps1` runs `tests/src/test/vba` in a hidden Access
  (VBE + `References.AddFromFile`, no trust setting needed; `Application.Run` wants `[ref]` args).
  The Claude desktop app is MSIX-packaged: processes started from it (this shell included, even
  unsandboxed) write `HKCU` to a private copy, so COM servers they register are invisible to
  Office, which COM starts outside the package. The user runs `-Dcom.vba` builds from their own
  terminal; the other script tests work in-package because cscript/PowerShell run inside it too.
- `comserver/PascalJavaBridgeCom.dpr`: Delphi in-process COM server (hand-written class factory
  and `DllRegisterServer`/`DllInstall`, no TComObject/type library). CLSID is name-based
  (`pascal-java-bridge-com-clsid:PascalJavaBridge.JVM`); keep it stable. PowerShell sees no
  properties without type info, so every entry member also works as a method call.
- `maven-plugin/`: `GenerateMojo` (`pascal-java-bridge:generate`, phase `process-classes`).
- `tests/`: demo Java classes (`demo.*`: `Torture` covers name collisions, `CallbackHost`
  covers callbacks) and `src/test/pascal/TestBindings.pas`; `TestCom.pas` (Delphi) tests
  JavaBridgeCom through `OleVariant` late binding, without COM registration; `TestComEarly.pas`
  tests the generated `JDemoCom` in both layouts (both `JDemo`s are generated with `<com>true</com>`;
  the per-package server is compiled only, since it has the same CLSID as the one the scripts register).
  `src/test/script/TestComEarly.ps1` converts the registered .tlb with .NET's `TypeLibConverter`
  (no tlbimp needed) and compiles a C# early-bound client with `Add-Type`.
  `TestArtifacts.pas` (FPC and Delphi) uses `JMavenApi`, generated by the execution
  `maven-artifact` from `org.apache.maven:maven-plugin-api:3.8.1` (in the local repository
  because the plugin module compiles against it, so no network is needed), with
  `<includes combine.self="override"/>`; the JVM's class path is only `JMavenApiClassPath`.
  That execution also has `<com>true</com>`: `JMavenApiComServer.dll` is built into the generated
  folder next to `lib`, and `TestArtifactsCom.pas` (Delphi, run from another folder) loads it with
  `LoadLibrary` + `DllGetClassObject` (no registration), without and with `Start`. A COM unit made
  from artifacts passes `<unit>ClassPath(JrComLibDir)` to `JrComStart`/`JrComEnsureVM`;
  `JrComLibDir` uses `GetModuleName(HInstance)` (the DLL, not the host's `ParamStr(0)`).
  Every COM JVM start (late-bound `Start` and `EnsureVM`, generated `JrComStart`/`JrComEnsureVM`)
  goes through `JavaComStartVM` in `JavaBridgeCom`, which reads `<module>.ini` next to the module
  (`JavaComSettings`: [Java] JavaHome/JvmPath, [ClassPath] with `*.jar` wildcards, [Options];
  unknown names are errors). Order: client class path, file, lib; file options, then the
  client's. `TestComConfig.pas` writes its own `TestComConfig.ini` and removes `JAVA_HOME`.

## Generated code model (keep these invariants)

- For each Java type: interface `IJFoo` (instance members, parent = nearest wrapped superclass /
  first wrapped super-interface, root `IJavaObject`); record `TJFoo` (`New`, statics, `Cast`,
  `IsInstance`, `Implement`); class `TJFooImpl` with **one method resolution clause per name**
  (`function IJFoo.bar = J_7;`), mapping to overloaded `J_n` methods. FPC can't have one clause per overload.
  Delphi binds only one overload per clause, so for overloaded names the clause is `{$IFDEF FPC}` and
  Delphi gets `reintroduce; overload;` forwarders with the interface name (`delphiForwarders`).
  `IMPL_MEMBERS` (`JavaGlobalRef`, `CreateFrom*`, called by bodies) are therefore never overloaded.
- **No naming collisions, ever.** Pascal is case-insensitive. All identifiers go through `Scope.claim`
  (global) or `allocate` (per member table); keywords are escaped with `&`, and `RESERVED` holds runtime
  and System names. Use `_n` suffixes, `p`/`p_` parameter prefixes chosen per table, `_uXXXX`
  for non-ASCII, and qualified type names when simple names clash. Any new generated identifier must be
  claimed the same way. `demo.Torture` exists to break this; extend it when adding naming logic.
- GUIDs are name-based (`pascal-java-bridge:` / `pascal-java-bridge-callback:` + class name) so
  output is deterministic. Output files are written only when changed (`writeIfChanged`).
- Bodies are generated **before** the `var GClasses/GMethods/GFields` block is printed because
  they can allocate class slots. Use `cSlot/mSlot/fSlot`; they are global in single-unit mode
  and per unit in per-package mode.
- Unit-per-package mode: all `IJ*` interfaces in `<unit>`; records and impl classes in
  `<unit>_<package>` (impl classes in the interface section, because subclasses in other units
  inherit them). Packages whose impl-parent relations form a cycle (Tarjan SCC) share one unit.
  Cross-unit references from bodies go through `implRef()` so the implementation `uses` is right.
- Single-unit output must stay byte-identical unless a change is intended. Diff the generated
  `tests/target/generated-sources/pascal/JDemo.pas` before and after.

## Runtime gotchas learned the hard way

- Constructors: `GetMethodID`, not `GetStaticMethodID` (`isStatic=False` for CTOR).
- Threads auto-attach as **daemon** threads; `JavaStopVM` hangs if a non-daemon thread stays
  attached. Hidden temporaries released after `JavaDetachThread` re-attach the thread, so avoid
  them in shutdown paths and tests.
- FPU exceptions are masked per thread (the JVM needs it). FPC on Unix needs `cthreads` first in
  the program's `uses`.
- The JVM uses SIGSEGV internally; signal handlers installed after `JavaStartVM` need `libjsig`.
- Windows: `jimage.dll` loads `zip.dll` by name (which imports `java.dll` by name). A host program
  doesn't have the JDK's `bin` as its directory, so another JDK on the PATH supplied them (32-bit
  crash in jimage). `LoadJvmSymbol` preloads the JDK's own `java.dll` and `zip.dll` by full path,
  after `jvm.dll`.
- Win64 hides calling-convention bugs (one convention; structs > 8 bytes go by pointer). COM
  `[in] VARIANT` must be a plain `OleVariant` value parameter, not `const` (by reference on Win32).
  Test 32-bit after touching ABI-level code.
- `LoadJvmSymbol` checks first: a missing file ("No JVM at") and, on Windows, `CheckJvmMachine`
  (the PE machine type of `jvm.dll` against the process's, a typed constant chosen with
  `{$IF defined(CPUX64) or defined(CPUX86_64)}` etc.). Constant conditions such as
  `if SizeOf(Pointer) = 8` make FPC warn about unreachable code, which `-Sew` turns into errors:
  use `{$IF}` or typed constants. `TestBindings` has 4 Windows-only JVM checks (79 there, 75 elsewhere).
- Windows without `JAVA_HOME`: `DefaultLibJvmPath` uses `JavaRegistryJvmPath` (HKCU then HKLM;
  JavaSoft JDK/JRE with CurrentVersion first, Eclipse Adoptium and Microsoft `<ver>\hotspot\MSI`
  Path, Azul Zulu InstallationPath; newest version >= 17 whose jvm.dll exists with the right
  machine type). advapi32 is declared in the unit, so no Windows/registry unit is needed. The
  test builds a fake tree under `HKCU\SOFTWARE\PascalJavaBridgeTest` (KeyPrefix) and deletes it.
  JDKs on this machine are unzipped, so nothing real is registered here.

## Known issues / limits

- FPC 3.2.2 crashes with an internal error (`EListError: List index exceeds bounds (-1)`) on huge
  single units (e.g. `java.**`, 430k lines). This is a compiler bug; `--unit-per-package` avoids it.
- Delphi 11 (dcc64/dcc32) compiles both layouts and passes the tests.
  Delphi differences found so far: no `PtrUInt` (use `NativeUInt`), directive
  order `overload; static;` (not `static; overload;`), string literals max 255 elements (`pasStr`
  splits them), `'lit' + AnsiChar` is a UnicodeString. No FPC-only syntax, no macros.
  FPC 3.2.4 on Win64 passes too (both layouts); FPC i386-win32 has not been tested.
- Callbacks support Java interfaces only (Proxy).

## Planned work

- **COM / Automation for Delphi** (late binding via a generic `TJavaDispatch`, early binding via
  generated dual interfaces and a type library): see [docs/com-automation.md](docs/com-automation.md).
  It is a proposal, not implemented, and it starts with getting Delphi to compile the project at
  all (step 0). The in-proc vs out-of-proc decision is still open.
- Lazarus/FpDebug stops on the JVM's intentional `SIGSEGV`: README "Debugging in Lazarus".

## Maven / Eclipse

- m2e can't resolve a Maven plugin built in the same workspace, so the plugin execution in
  `tests/pom.xml` lives in profile `generate-pascal` (active when `!m2e.version`), and the
  handler's exec execution has `<?m2e ignore?>`. Check Eclipse compatibility with
  `mvn -B verify -Dm2e.version=2.6.0`.
- Plugin executions need an explicit `<phase>`, or `mvn clean` tries to resolve the unbuilt plugin.
- FPC does not create `-FU` directories; point them at a directory that already exists.
- XML comments in POMs must not contain `--`.

## Repository conventions

- GitHub: `maartenkroon/pascal-java-bridge`, MIT license. Commit as `maartenkroon`
  `<10675549+maartenkroon@users.noreply.github.com>` (already the local git config).
- Commit or push only when asked. The user pushes with their own token.
- `.gitignore` uses `/build/` (root only). A plain `build/` would ignore the source package
  `handler/src/main/java/pascaljavabridge/build/`.
- Update README.md (parameter tables, limitations, test counts) along with any user-visible change.
