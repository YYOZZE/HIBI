; 青合作社定制版。与希比分开安装，不覆盖希比-2023。
; 中文界面快捷方式：青合作社-项目管理；其余：TSING-PM

#define MyAppName "青合作社-项目管理"
#define MyAppNameEn "TSING-PM"
#ifndef MyAppVersion
#define MyAppVersion "4.0.7"
#endif
#define MyAppPublisher "TSINGCOOP"
#define MyAppExeName "TSING-PM.exe"
#define SourceDir "I:\TSINGDIGITAL\HIBI-2023\build\windows\x64\runner\Release"
#define AppIcon "I:\TSINGDIGITAL\HIBI-2023\HB-TSING版本\brand\app_icon.ico"

[Setup]
AppId={{C4E8A1B7-6D2F-4A93-9E15-7B0C2D8F41A6}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppNameEn} {#MyAppVersion} 定制版
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppNameEn}
DefaultGroupName={#MyAppNameEn}
OutputDir=I:\TSINGDIGITAL\HIBI-2023\HB-TSING版本\release
OutputBaseFilename=TSING-PM_Setup_{#MyAppVersion}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
ChangesAssociations=yes
SetupIconFile={#AppIcon}
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName} {#MyAppVersion} 定制版

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "I:\TSINGDIGITAL\HIBI-2023\assets\icons\hbm_file_icon.ico"; DestDir: "{app}"; Flags: ignoreversion

[Registry]
Root: HKCR; Subkey: ".hbm"; ValueType: string; ValueName: ""; ValueData: "TsingPmMindNode"; Flags: uninsdeletevalue
Root: HKCR; Subkey: "TsingPmMindNode"; ValueType: string; ValueName: ""; ValueData: "青合作社思维节点"; Flags: uninsdeletekey
Root: HKCR; Subkey: "TsingPmMindNode\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\hbm_file_icon.ico,0"
Root: HKCR; Subkey: "TsingPmMindNode\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; Check: IsChineseUI
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; Tasks: desktopicon; Check: IsChineseUI
Name: "{autoprograms}\{#MyAppNameEn}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; Check: not IsChineseUI
Name: "{autodesktop}\{#MyAppNameEn}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; Tasks: desktopicon; Check: not IsChineseUI

[Run]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""TSING-PM File Transfer In"""; Flags: runhidden waituntilterminated
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""TSING-PM File Transfer Out"""; Flags: runhidden waituntilterminated
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""TSING-PM File Transfer In"" dir=in action=allow program=""{app}\{#MyAppExeName}"" enable=yes profile=private,public"; Flags: runhidden waituntilterminated
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""TSING-PM File Transfer Out"" dir=out action=allow program=""{app}\{#MyAppExeName}"" enable=yes profile=private,public"; Flags: runhidden waituntilterminated
Filename: "{sys}\ie4uinit.exe"; Parameters: "-ClearIconCache"; Flags: runhidden waituntilterminated skipifdoesntexist
Filename: "{sys}\ie4uinit.exe"; Parameters: "-show"; Flags: runhidden waituntilterminated skipifdoesntexist
Filename: "{app}\{#MyAppExeName}"; Description: "启动 {#MyAppName}"; Flags: nowait postinstall skipifsilent; Check: IsChineseUI
Filename: "{app}\{#MyAppExeName}"; Description: "Launch {#MyAppNameEn}"; Flags: nowait postinstall skipifsilent; Check: not IsChineseUI

[UninstallRun]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""TSING-PM File Transfer In"""; Flags: runhidden waituntilterminated; RunOnceId: "RemoveTsingPmFirewallIn"
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""TSING-PM File Transfer Out"""; Flags: runhidden waituntilterminated; RunOnceId: "RemoveTsingPmFirewallOut"

[Code]
function GetUserDefaultUILanguage: Cardinal; external 'GetUserDefaultUILanguage@kernel32.dll stdcall';

function IsChineseUI: Boolean;
var
  LangId: Cardinal;
begin
  LangId := GetUserDefaultUILanguage;
  Result := (LangId and $03FF) = $04;
end;
