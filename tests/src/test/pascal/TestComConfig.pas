program TestComConfig;

{ The settings file of the COM servers: <module>.ini next to the module the COM units are linked
  into, here this program (TestComConfig.ini). The test writes it, removes JAVA_HOME from its
  environment, and starts the JVM without a class path of its own, so the JVM, class path and
  options can only come from the file. Delphi only.
  usage: TestComConfig late|generated --javahome <dir> --classes <dir> --lib <dir> [--checkjni]
    late:      JavaComJVM (late binding), a class used before Start
    generated: JDemoCom (early binding), Start('', client options) }

{$APPTYPE CONSOLE}

uses
  Winapi.Windows, Winapi.ActiveX, System.SysUtils, System.Variants, System.Classes,
  System.Win.ComObj, JavaBridge, JavaBridgeCom, JavaBridgeAuto, JDemoCom;

var
  Failures: Integer = 0;

procedure Check(Cond: Boolean; const What: string);
begin
  if Cond then
    WriteLn('  ok   ', What)
  else
  begin
    WriteLn('  FAIL ', What);
    Inc(Failures);
  end;
end;

procedure WriteIni(const Text: string);
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Text := Text;
    L.SaveToFile(JavaComSettingsFile, TEncoding.UTF8);
  finally
    L.Free;
  end;
end;

function RaisesWith(const Expect: string): Boolean;
begin
  Result := False;
  try
    JavaComSettings;
  except
    on E: EJavaError do
      Result := Pos(Expect, E.Message) > 0;
  end;
end;

procedure RunLate;
var
  J: OleVariant;
begin
  J := JavaComJVM;
  Check(not J.Running, 'JVM not running yet');
  { no Start: the first class starts the JVM with the settings }
  Check(J.New('demo.Greeter', '>> ').decorate('x') = '>> x', 'class from the [ClassPath] folder (relative entry)');
  Check(J.Running, 'JVM started by the first use');
  Check(J.New('org.apache.maven.plugin.logging.SystemStreamLog').isInfoEnabled,
    'class from a jar of the [ClassPath] wildcard lib\*.jar');
  Check(J.Static('java.lang.System').getProperty('pjb.config') = 'yes', '[Options] given to the JVM');
end;

procedure RunGenerated;
var
  E: IJDemoEntry;
  Sys: OleVariant;
begin
  E := JDemoComEntry;
  Check(not E.Running, 'JVM not running yet');
  Check(E.Start('', VarArrayOf(['-Dpjb.client=yes', '-Dpjb.config=client'])),
    'Start with an empty class path and options of its own');
  Check(E.Greeter.add(40, 2) = 42, 'class from the [ClassPath] folder');
  Sys := JavaComJVM;
  Sys := Sys.Static('java.lang.System');
  Check(Sys.getProperty('pjb.client') = 'yes', 'the client''s options');
  Check(Sys.getProperty('pjb.config') = 'client', 'the client''s option comes after the file''s, so it wins');
end;

var
  Mode, JavaHome, Classes, Lib, Opt, Ini: string;
  S: TJavaComSettings;
  I: Integer;
begin
  CoInitialize(nil);
  Mode := ParamStr(1);
  JavaHome := '';
  Classes := '';
  Lib := '';
  Opt := '';
  I := 2;
  while I <= ParamCount do
  begin
    if (ParamStr(I) = '--javahome') and (I < ParamCount) then begin Inc(I); JavaHome := ParamStr(I); end
    else if (ParamStr(I) = '--classes') and (I < ParamCount) then begin Inc(I); Classes := ParamStr(I); end
    else if (ParamStr(I) = '--lib') and (I < ParamCount) then begin Inc(I); Lib := ParamStr(I); end
    else if ParamStr(I) = '--checkjni' then Opt := '-Xcheck:jni';
    Inc(I);
  end;
  WriteLn('COM server settings file (', Mode, ')');
  try
    Check(SameText(JavaComSettingsFile, ChangeFileExt(ParamStr(0), '.ini')), 'file name: <module>.ini');
    WriteIni('[Java]'#13#10'JavaHom=x');
    Check(RaisesWith('line 2: unknown key JavaHom'), 'unknown key: error with file and line');
    WriteIni('[Jvm]');
    Check(RaisesWith('unknown section [Jvm]'), 'unknown section: error');

    { only the file can say where the JVM is: %PJB_TEST_JAVA_HOME% is expanded }
    SetEnvironmentVariable('PJB_TEST_JAVA_HOME', PChar(JavaHome));
    SetEnvironmentVariable('JAVA_HOME', nil);
    Ini := '; written by TestComConfig'#13#10
      + '[Java]'#13#10
      + 'JavaHome=%PJB_TEST_JAVA_HOME%'#13#10
      + '[ClassPath]'#13#10
      + ExtractRelativePath(ExtractFilePath(ParamStr(0)), IncludeTrailingPathDelimiter(Classes)) + #13#10
      + IncludeTrailingPathDelimiter(Lib) + '*.jar'#13#10
      + '[Options]'#13#10
      + '-Dpjb.config=yes'#13#10;
    if Opt <> '' then
      Ini := Ini + Opt + #13#10;
    WriteIni(Ini);
    S := JavaComSettings;
    Check(SameText(S.JvmPath, IncludeTrailingPathDelimiter(JavaHome) + 'bin\server\jvm.dll'),
      'JavaHome (with %VARIABLE%) gives jvm.dll');
    Check((Pos(ExcludeTrailingPathDelimiter(ExpandFileName(Classes)), S.ClassPath) = 1)
      and (Pos('maven-plugin-api-3.8.1.jar', S.ClassPath) > 0), 'class path: relative entry made absolute, wildcard expanded');
    Check((Length(S.Options) >= 1) and (S.Options[0] = '-Dpjb.config=yes'), 'options');

    if Mode = 'generated' then
      RunGenerated
    else
      RunLate;
  except
    on Ex: Exception do
    begin
      WriteLn('UNEXPECTED ', Ex.ClassName, ': ', Ex.Message);
      Inc(Failures);
    end;
  end;
  WriteLn;
  if Failures = 0 then
    WriteLn('ALL TESTS PASSED')
  else
    WriteLn(Failures, ' TEST(S) FAILED');
  ExitCode := Failures;
end.
