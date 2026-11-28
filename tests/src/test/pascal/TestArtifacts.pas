program TestArtifacts;

{ Exercises a unit generated from a Maven artifact (the generator's --artifact, the plugin's
  <artifacts>): JMavenApi, from org.apache.maven:maven-plugin-api:3.8.1. The generator copied the
  artifact's jar and its dependencies to a lib folder and wrote JMavenApiClassPath; the JVM gets
  its class path only from that function. Compiles with FPC and Delphi.
  usage: TestArtifacts [--checkjni] [--lib <dir>]   (default: lib next to the program) }

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}
{$IFDEF MSWINDOWS}{$APPTYPE CONSOLE}{$ENDIF}

uses
  {$IFDEF FPC}
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils,
  {$ELSE}
  System.SysUtils,
  {$ENDIF}
  JavaBridge, JMavenApi;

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

{ In a procedure of its own, so the wrappers are released before JavaStopVM. }
procedure Run;
var
  Log: IJSystemStreamLog;
  Ex: IJMojoExecutionException;
  Desc: IJPluginDescriptor;
begin
  Log := TJSystemStreamLog.New;
  Check(Log.isInfoEnabled and not Log.isDebugEnabled, 'class from the artifact''s jar (SystemStreamLog)');
  Ex := TJMojoExecutionException.New('boom');
  Check(Ex.getMessage = 'boom', 'constructor and a method inherited from an unwrapped class');
  { PluginDescriptor extends a class of the dependency org.eclipse.sisu.plexus }
  Desc := TJPluginDescriptor.New;
  Desc.setGroupId('org.example');
  Check(Desc.getGroupId = 'org.example', 'class that needs a dependency jar at run time');
end;

var
  LibDir, CP: string;
  CheckJni: Boolean;
  I: Integer;
begin
  LibDir := '';
  CheckJni := False;
  I := 1;
  while I <= ParamCount do
  begin
    if ParamStr(I) = '--checkjni' then
      CheckJni := True
    else if (ParamStr(I) = '--lib') and (I < ParamCount) then
    begin
      Inc(I);
      LibDir := ParamStr(I);
    end;
    Inc(I);
  end;
  WriteLn('Maven artifact org.apache.maven:maven-plugin-api:3.8.1');
  CP := JMavenApiClassPath(LibDir);
  Check((Pos('maven-plugin-api-3.8.1.jar', CP) > 0) and (Pos('plexus-utils-3.2.1.jar', CP) > 0),
    'class path function lists the artifact and its dependencies');
  try
    if CheckJni then
      JavaStartVM('', ['-Djava.class.path=' + CP, '-Xcheck:jni'])
    else
      JavaStartVM('', ['-Djava.class.path=' + CP]);
    Run;
    JavaStopVM;
  except
    on E: Exception do
    begin
      WriteLn('UNEXPECTED ', E.ClassName, ': ', E.Message);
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
