#define Product "{cm:PlayerName}"
#define Binary "MikazsukisPlaylist.exe"
[Setup]
AppId=MikazsukisPlaylist
AppName={#Product}
AppVersion={#Version}
VersionInfoVersion={#Version}.0
AppPublisher=Mikazsuki
AppPublisherURL=https://music.mikazsuki.top/
AppUpdatesURL=https://music.mikazsuki.top/
DefaultDirName={localappdata}\Programs\MikazsukisPlaylist
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
DisableDirPage=no
DisableProgramGroupPage=yes
OutputBaseFilename=MikazsukisPlaylist-windows-x64-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#Binary}
Compression=lzma2/fast
SolidCompression=yes
; Older tray builds may hide on close. Limit Restart Manager to the
; player executable in the selected installation directory.
CloseApplicationsFilter={#Binary}
CloseApplications=force
RestartApplications=no
ChangesAssociations=no

[Languages]
Name: "zhcn"; MessagesFile: "{#Chinese}"
Name: "en"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
zhcn.PlayerName=月律
en.PlayerName=Lunote

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Files]
Source: "{#Payload}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#CRT}\*.dll"; DestDir: "{app}"

[Icons]
Name: "{userprograms}\{#Product}"; Filename: "{app}\{#Binary}"; WorkingDir: "{app}"
Name: "{userdesktop}\{#Product}"; Filename: "{app}\{#Binary}"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#Binary}"; WorkingDir: "{app}"; Description: "{cm:LaunchProgram,{#Product}}"; Flags: nowait postinstall skipifsilent
