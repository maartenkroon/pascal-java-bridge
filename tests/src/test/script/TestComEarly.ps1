# Tests the generated COM server PascalJavaBridge.JDemo (JDemoComServer.dll, registered) from
# Windows PowerShell (properties through the type library) and from C#, early bound: the
# registered .tlb is converted to an interop assembly (what tlbimp does) and C# calls the dual
# interfaces through their vtables.
# Usage: powershell -NoProfile -File TestComEarly.ps1 <classpath> <jvm.dll> <JDemoComServer.tlb>
param([string]$ClassPath, [string]$JvmPath, [string]$TypeLib)
$failures = 0
function Check($cond, $what) {
    if ($cond) { "  ok   $what" } else { "  FAIL $what"; $script:failures++ }
}

"PowerShell (type library)"
$e = New-Object -ComObject PascalJavaBridge.JDemo
$e.JvmPath = $JvmPath
Check ($e.JvmPath -eq $JvmPath) "property put/get on the entry"
[void]$e.Start($ClassPath, "-Xcheck:jni")
Check $e.Running "Running (property)"
$t = $e.Torture.New()
Check ($t.counter_1 -eq 41) "field as property"
$t.counter_1 = 5
Check ($t.counter() -eq 6) "property put"
Check ($e.Integer -eq $null) "no member for unwrapped classes"
Check ($t.over_3(1) -eq "int") "overload by unique name"
$l = $e.ArrayList.New()
[void]$l.add(1); [void]$l.add(2); [void]$l.add(3)
Check ((($l | ForEach-Object { $_ }) | Measure-Object -Sum).Sum -eq 6) "pipeline enumeration (_NewEnum)"
Check (($t | Get-Member -Name counter_1).Definition -like "int counter_1*") "typed members (Get-Member)"
$msg = ""
try { $t.fail("boom") } catch { $msg = $_.Exception.Message }
Check ($msg -like "*boom*") "Java exception ($msg)"

"C# (early bound through an interop assembly)"
$dir = Join-Path ([IO.Path]::GetTempPath()) ("pjb-interop-" + [Guid]::NewGuid())
New-Item -ItemType Directory $dir | Out-Null
$ErrorActionPreference = "Stop"   # a C# compile error must fail the test
try {
    Add-Type -TypeDefinition @"
using System;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
public static class PjbTlbConv {
    [DllImport("oleaut32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    static extern void LoadTypeLibEx(string file, int regkind, out ITypeLib lib);
    class Sink : ITypeLibImporterNotifySink {
        public void ReportEvent(ImporterEventKind kind, int code, string msg) { }
        public Assembly ResolveRef(object typeLib) { return null; }
    }
    public static void Convert(string tlb, string dll) {
        ITypeLib lib;
        LoadTypeLibEx(tlb, 2, out lib);
        var ab = new TypeLibConverter().ConvertTypeLibToAssembly(lib, dll, TypeLibImporterFlags.None,
            new Sink(), null, null, "JDemoInterop", null);
        ab.Save(System.IO.Path.GetFileName(dll));
    }
}
"@
    $interop = Join-Path $dir "JDemoInterop.dll"
    [PjbTlbConv]::Convert($TypeLib, $interop)
    Check (Test-Path $interop) "interop assembly from the .tlb"
    Add-Type -ReferencedAssemblies $interop -TypeDefinition @"
using System;
using JDemoInterop;
public static class PjbEarly {
    public static int Run(Action<bool, string> check) {
        var e = (IJDemoEntry)Activator.CreateInstance(Type.GetTypeFromProgID("PascalJavaBridge.JDemo"));
        check(e.Running, "entry through a typed interface");
        IJGreeterClass g = e.Greeter;
        check(g.add(40, 2) == 42, "static method (vtable)");
        IJTortureDisp t = e.Torture.New();
        check(t.over_3(1) == "int" && t.over_2("s") == "String" && t.over(1.5) == "Base.double", "overloads");
        t.counter_1 = 9;
        check(t.counter_1 == 9 && t.counter() == 10, "property");
        check(t.@type() == 1, "keyword member");
        IJBaseDisp b = t.self();
        check(b.who() == "Torture", "wrapped result typed as IJBaseDisp");
        check(b is IJTortureDisp && ((IJTortureDisp)b).over_3(1) == "int", "result has its run-time class (cast to IJTortureDisp)");
        IJListDisp l = t.list("a", "b");
        check(l.size() == 2 && (string)l.@get(1) == "b", "List result, VARIANT element");
        check(l is IJArrayListDisp, "List result is an IJArrayListDisp (run-time class)");
        IJArrayListDisp al = e.ArrayList.New();
        var asList = (IJListDisp)al;
        asList.add("z");
        check(al.size() == 1 && (string)asList.@get(0) == "z", "ArrayList cast to IJListDisp (extra interface)");
        var arr = (Array)t.squares(4);
        check(arr.Length == 4 && (int)arr.GetValue(3) == 9, "int[] as SAFEARRAY");
        check(t.sum(new object[] { 1, 2, 3 }) == 6, "object[] -> int[]");
        IJStringBuilderDisp sb = e.StringBuilder.New_1("ab");
        sb.append("c").append_1(1);
        check(sb.toString() == "abc1", "fluent StringBuilder");
        check(t.over_5(sb) == "StringBuilder", "wrapped argument");
        IJHashMapDisp m = e.HashMap.New();
        m.put("k", 42);
        check((int)m.@get("k") == 42, "HashMap with VARIANTs");
        // the default member (DISPID 0) is an indexer; Count and Item on collections
        m["n"] = "x";
        check((string)m["n"] == "x" && m.Count == 2 && (int)m.get_Item("k") == 42, "map[key] = v (put), Count, Item");
        check((string)l[1] == "b" && l.Count == 2, "list[index], Count");
        l[1] = "c";
        check((string)l.@get(1) == "c", "list[index] = v (set)");
        // value types: DateTime, decimal, byte[], object[,]
        IJValuesClass vl = e.values;   // "values": Map.values() claimed the spelling first
        check((DateTime)vl.nextDay(new DateTime(2024, 2, 28)) == new DateTime(2024, 2, 29), "DateTime -> LocalDate -> DateTime");
        check((decimal)vl.add(1.25m, 2m) == 3.25m && (decimal)vl.big() == 12345678901234567890.123456789m, "decimal <-> BigDecimal, exact");
        var bs = (byte[])vl.bytes(4);
        check(bs.Length == 4 && bs[3] == 150 && vl.sum(bs) == 300, "byte[] both ways");
        var tb = (object[,])vl.table();
        check(tb.GetLength(0) == 2 && (string)tb[1, 0] == "c" && vl.join(tb) == "a,b;c,d", "object[,] both ways");
        try { t.fail("boom"); check(false, "exception"); }
        catch (System.Runtime.InteropServices.COMException ex) { check(ex.Message.Contains("boom"), "Java exception -> COMException"); }

        // typed callbacks: C# classes implementing the generated callback interfaces
        var calc = new Calc { Entry = e };
        string s = e.CallbackHost.useCalculator(e.CallbackHost_Calculator.Implement(calc));
        check(s.StartsWith("5,3.0,true,calc:cs,[0, 1, 4],ww,"), "typed Calculator implemented in C# (" + s + ")");
        var listener = new Listener();
        IJCallbackHost_ListenerDisp jl = e.CallbackHost_Listener.Implement(listener);
        IJCallbackHostDisp host = e.CallbackHost.New();
        host.addListener(jl);
        host.fire("x", 5);
        check(listener.Log == "x=5;", "typed Listener, called from Java");
        string r = e.CallbackHost.runCatching(e.Runnable.Implement(new Failing()));
        check(r.Contains("RuntimeException") && r.Contains("cs boom"), "C# exception -> Java RuntimeException (" + r + ")");
        return 0;
    }
}
public class Calc : IJCallbackHost_CalculatorCallbackDisp {
    public IJDemoEntry Entry;
    public int apply(int a, int b) { return a + b; }
    public string name() { return "cs"; }
    public object range(int n) { var r = new int[n]; for (int i = 0; i < n; i++) r[i] = i * i; return r; }
    public double scale(double x) { return x * 2; }
    public bool test(long v, string c) { return v == 5 && c == "x"; }
    public IJListDisp wrap(string s) {
        IJArrayListDisp a = Entry.ArrayList.New();
        a.add(s + s);
        // "list", not "List": a type library has one spelling per name, and Torture.list() came first
        return Entry.list.Cast(a);
    }
}
public class Listener : IJCallbackHost_ListenerCallbackDisp {
    public string Log = "";
    public void onEvent(string name, int value) { Log += name + "=" + value + ";"; }
}
public class Failing : IJRunnableCallbackDisp {
    public void run() { throw new InvalidOperationException("cs boom"); }
}
"@
    # output of a script block called as a .NET delegate does not reach the pipeline: Write-Host
    [void][PjbEarly]::Run([Action[bool, string]] {
        param($c, $w)
        if ($c) { Write-Host "  ok   $w" } else { Write-Host "  FAIL $w"; $script:failures++ }
    })
} catch {
    "  FAIL C# section: $($_.Exception.Message)"
    $failures++
} finally {
    Remove-Item -Recurse -Force $dir -ErrorAction SilentlyContinue
}

""
if ($failures -eq 0) { "ALL TESTS PASSED" } else { "$failures TEST(S) FAILED" }
exit $failures
