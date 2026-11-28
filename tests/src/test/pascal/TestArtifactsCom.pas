program TestArtifactsCom;

{ The generated COM server of a unit made from a Maven artifact (JMavenApiComServer.dll, from
  org.apache.maven:maven-plugin-api:3.8.1) takes its class path from the folder lib next to the
  DLL. This program lives elsewhere: it loads the DLL itself (LoadLibrary, DllGetClassObject; no
  COM registration) and never passes a class path.
  usage: TestArtifactsCom <JMavenApiComServer.dll> [--start]
    without --start: a class is used before Start, so the server starts the JVM itself;
    --start: Start with an empty class path and -Xcheck:jni. Delphi only. }

{$APPTYPE CONSOLE}

uses
  Winapi.Windows, Winapi.ActiveX, System.SysUtils, System.Win.ComObj, JMavenApiCom;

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

type
  TDllGetClassObject = function(const CLSID, IID: TGUID; var Obj): HResult; stdcall;

function LoadEntry(const Dll: string): IJMavenApiEntry;
var
  H: HMODULE;
  GetClassObject: TDllGetClassObject;
  Factory: IClassFactory;
begin
  H := LoadLibrary(PChar(Dll));
  if H = 0 then
    RaiseLastOSError;
  @GetClassObject := GetProcAddress(H, 'DllGetClassObject');
  OleCheck(GetClassObject(CLASS_JMavenApi, IClassFactory, Factory));
  OleCheck(Factory.CreateInstance(nil, IJMavenApiEntry, Result));
end;

procedure Run(const Dll: string; UseStart: Boolean);
var
  E: IJMavenApiEntry;
  Log: IJSystemStreamLogDisp;
  Desc: IJPluginDescriptorDisp;
begin
  E := LoadEntry(Dll);
  Check(not E.Running, 'JVM not running yet');
  if UseStart then
    Check(E.Start('', '-Xcheck:jni'), 'Start with an empty class path');
  Log := E.SystemStreamLog.New;
  Check(E.Running, 'JVM running');
  Check(Log.isInfoEnabled and not Log.isDebugEnabled, 'class from the artifact''s jar, found through lib next to the DLL');
  { PluginDescriptor extends a class of the dependency org.eclipse.sisu.plexus }
  Desc := E.PluginDescriptor.New;
  Desc.setGroupId('org.example');
  Check(Desc.getGroupId = 'org.example', 'class that needs a dependency jar from lib');
end;

var
  UseStart: Boolean;
begin
  CoInitialize(nil);
  UseStart := (ParamCount >= 2) and (ParamStr(2) = '--start');
  if UseStart then
    WriteLn('COM server of a Maven artifact: Start('''', options)')
  else
    WriteLn('COM server of a Maven artifact: a class used before Start');
  try
    Check(ParamCount >= 1, 'DLL given');
    Run(ParamStr(1), UseStart);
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
