; Pikselhane Windows kurulum betiği (Inno Setup 6)
#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif

[Setup]
AppId={{8C1B5E2A-6F4D-4B7E-9A51-3D2C7E9F1A10}
AppName=Pikselhane
AppVersion={#MyAppVersion}
AppPublisher=Pikselhane
DefaultDirName={autopf}\Pikselhane
DefaultGroupName=Pikselhane
DisableProgramGroupPage=yes
OutputDir=Output
OutputBaseFilename=Pikselhane-Kurulum
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ChangesAssociations=yes
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\pikselhane.exe
WizardStyle=modern

[Languages]
Name: "turkish"; MessagesFile: "compiler:Languages\Turkish.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "assoc"; Description: "Fotoğraf ve videoları Pikselhane ile açabileyim (Birlikte Aç listesine ekle)"; GroupDescription: "Dosya ilişkilendirme:"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Pikselhane"; Filename: "{app}\pikselhane.exe"
Name: "{autodesktop}\Pikselhane"; Filename: "{app}\pikselhane.exe"; Tasks: desktopicon

[Registry]
Root: HKA; Subkey: "Software\Classes\Pikselhane.Medya"; ValueType: string; ValueName: ""; ValueData: "Pikselhane ile görüntüle"; Flags: uninsdeletekey; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\Pikselhane.Medya\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\pikselhane.exe,0"; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\Pikselhane.Medya\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\pikselhane.exe"" ""%1"""; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\Applications\pikselhane.exe"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "Pikselhane"; Flags: uninsdeletekey; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\Applications\pikselhane.exe\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\pikselhane.exe"" ""%1"""; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.jpg\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.jpeg\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.png\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.gif\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.bmp\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.webp\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.mp4\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.mov\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.avi\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.mkv\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.wmv\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.tif\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.tiff\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc
Root: HKA; Subkey: "Software\Classes\.pdf\OpenWithProgids"; ValueType: string; ValueName: "Pikselhane.Medya"; ValueData: ""; Flags: uninsdeletevalue; Tasks: assoc

[Run]
Filename: "{app}\pikselhane.exe"; Description: "{cm:LaunchProgram,Pikselhane}"; Flags: nowait postinstall skipifsilent
