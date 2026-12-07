; برنامج تثبيت «حساباتي» لويندوز، يُبنى في build.yml بأداة Inno Setup.
; يُثبَّت لكل مستخدم في AppData دون صلاحيات مدير، والتحديث يُثبَّت فوق السابق.
; لا يُغيَّر AppId أبداً: به يعرف ويندوز أن الملف الجديد تحديث للبرنامج نفسه.
; بيانات المستخدم في %APPDATA%\Hesabati\Hesabati، خارج مجلد البرنامج، فلا يمسّها التحديث ولا إلغاء التثبيت.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #error SourceDir must point to build\windows\x64\runner\Release
#endif

[Setup]
AppId={{66C5C31B-9771-460E-A6B8-CDAD8A24043D}
AppName=حساباتي
AppVersion={#AppVersion}
AppVerName=حساباتي {#AppVersion}
AppPublisher=Hesabati
VersionInfoVersion={#AppVersion}
VersionInfoProductName=Hesabati
DefaultDirName={localappdata}\Programs\Hesabati
DisableDirPage=yes
DefaultGroupName=حساباتي
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
OutputBaseFilename=Hesabati-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName=حساباتي
UninstallDisplayIcon={app}\Hesabati.exe
CloseApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\حساباتي"; Filename: "{app}\Hesabati.exe"
Name: "{autodesktop}\حساباتي"; Filename: "{app}\Hesabati.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Hesabati.exe"; Description: "{cm:LaunchProgram,حساباتي}"; Flags: nowait postinstall skipifsilent
