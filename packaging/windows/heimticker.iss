; Inno-Setup-Skript für HeimTicker (Entscheidung E6: EXE-Installer).
; Aufruf über build_windows.ps1, das die Version übergibt: iscc /DAppVersion=0.5.1 heimticker.iss
#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif

[Setup]
AppId={{7B0C2F51-3E8A-4E6B-9C55-2B7E0A1D4F10}
AppName=HeimTicker
AppVersion={#AppVersion}
AppPublisher=HeimTicker-Autoren
AppCopyright=Copyright (C) 2026 HeimTicker-Autoren, GPL-3.0-or-later
LicenseFile=..\..\LICENSE
DefaultDirName={autopf}\HeimTicker
DefaultGroupName=HeimTicker
DisableProgramGroupPage=yes
OutputDir=..\..\dist
OutputBaseFilename=heimticker-{#AppVersion}-setup
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
UninstallDisplayName=HeimTicker
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\HeimTicker.exe

[Languages]
Name: "german"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "Desktop-Verknüpfung anlegen"; Flags: unchecked
Name: "miniautostart"; Description: "Mini-Fenster bei der Anmeldung starten"; Flags: unchecked

[Files]
Source: "..\..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\THIRD_PARTY_LICENSES.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\assets\fonts\LICENSE-OFL.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Excludes: "tvlight.exe"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\..\build\windows\x64\runner\Release\tvlight.exe"; DestDir: "{app}"; DestName: "HeimTicker.exe"; Flags: ignoreversion

[InstallDelete]
; Programmdatei aus der Zeit vor der Umbenennung
Type: files; Name: "{app}\tvlight.exe"

[Icons]
Name: "{group}\HeimTicker"; Filename: "{app}\HeimTicker.exe"
Name: "{group}\HeimTicker Mini"; Filename: "{app}\HeimTicker.exe"; Parameters: "--mini"
Name: "{group}\HeimTicker deinstallieren"; Filename: "{uninstallexe}"
Name: "{autodesktop}\HeimTicker"; Filename: "{app}\HeimTicker.exe"; Tasks: desktopicon
Name: "{userstartup}\HeimTicker Mini"; Filename: "{app}\HeimTicker.exe"; Parameters: "--mini"; Tasks: miniautostart

[Run]
Filename: "{app}\HeimTicker.exe"; Description: "HeimTicker starten"; Flags: nowait postinstall skipifsilent
