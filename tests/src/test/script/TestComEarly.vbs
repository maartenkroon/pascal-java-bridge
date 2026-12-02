' Tests the generated COM server PascalJavaBridge.JDemo (JDemoComServer.dll, registered) from
' VBScript, which goes through IDispatch and the type library.
' Usage: cscript //nologo TestComEarly.vbs <classpath> <path of jvm.dll>
Option Explicit

Dim failures : failures = 0

Sub Check(cond, what)
  If cond Then
    WScript.Echo "  ok   " & what
  Else
    WScript.Echo "  FAIL " & what
    failures = failures + 1
  End If
End Sub

Dim e, t, l, item, sum, msg
Set e = CreateObject("PascalJavaBridge.JDemo")
WScript.Echo "VBScript (type library)"
e.JvmPath = WScript.Arguments(1)
Call Check(e.Start(WScript.Arguments(0), Array("-Xcheck:jni")), "Start")
Call Check(e.Greeter.add(40, 2) = 42, "static method")
Set t = e.Torture.New()
t.counter_1 = 3
Call Check(t.counter_1 = 3 And t.counter() = 4, "property put/get")
Call Check(t.over_3(1) = "int", "overload by unique name")
Dim b : Set b = t.self()
Call Check(b.over_3(1) = "int", "Base result is a Torture (run-time class)")
Dim l2 : Set l2 = t.list("a", "b")
l2.trimToSize
Call Check(l2.size() = 2, "List result has ArrayList's members (trimToSize)")
Set l = e.ArrayList.New()
l.add 1 : l.add 2 : l.add 3
sum = 0
For Each item In l
  sum = sum + item
Next
Call Check(sum = 6, "For Each (_NewEnum)")
Call Check(CStr(l) = "[1, 2, 3]", "default member without a key is toString")
Call Check(l(0) = 1 And l.Count = 3 And l.Item(2) = 3, "l(0), Count, Item")
l(1) = 20
Call Check(l.get(1) = 20, "l(1) = x (set)")
l(1) = 2
Dim m : Set m = e.HashMap.New()
m("k") = "v"
Call Check(m("k") = "v" And m.Count = 1, "m(""k"") = v (put)")
Dim vl : Set vl = e.Values
Call Check(vl.nextDay(#2/28/2024#) = #2/29/2024#, "Date -> LocalDate -> Date")
' VBScript has no Decimal type (nor CDec): only Currency in; early binding returns BigDecimal as Decimal
Call Check(vl.describe(CCur(1.5)) = "BigDecimal:1.5", "Currency -> BigDecimal")
Dim tb : tb = vl.table()
Call Check(UBound(tb, 1) = 1 And UBound(tb, 2) = 1 And tb(1, 0) = "c" And vl.join(tb) = "a,b;c,d", "2-dimensional arrays both ways")
Dim bs : bs = vl.bytes(4)
' VBScript can't index a Byte() array (Type mismatch); it reads one with MidB/AscB
Call Check(TypeName(bs) = "Byte()" And AscB(MidB(bs, 4, 1)) = 150 And vl.sum(bs) = 300, "byte[] as Byte() both ways")
Call Check(l.get(2) = 3, "VARIANT result")
On Error Resume Next
t.fail "boom"
msg = Err.Source & ": " & Err.Description
On Error GoTo 0
Call Check(InStr(msg, "java.lang.IllegalStateException") = 1, "Java exception (" & msg & ")")

WScript.Echo
If failures = 0 Then
  WScript.Echo "ALL TESTS PASSED"
Else
  WScript.Echo failures & " TEST(S) FAILED"
End If
WScript.Quit failures
