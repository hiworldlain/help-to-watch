; Help to Watch - Windows x64 Inno Setup Installer Script
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{7E84C2B9-6F1B-4D87-A4F1-8F59C8C71E02}
AppName=Help to Watch
AppVersion={#AppVersion}
AppPublisher=hiworldlain
AppPublisherURL=https://github.com/hiworldlain/help-to-watch
AppSupportURL=https://github.com/hiworldlain/help-to-watch/issues
DefaultDirName={autopf}\Help to Watch
DefaultGroupName=Help to Watch
AllowNoIcons=yes
OutputDir=..\dist
OutputBaseFilename=HelpToWatch-v{#AppVersion}-windows-x64-setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
CloseApplications=force

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Help to Watch"; Filename: "{app}\help_to_watch.exe"
Name: "{group}\Uninstall Help to Watch"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Help to Watch"; Filename: "{app}\help_to_watch.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\help_to_watch.exe"; Description: "{cm:LaunchProgram,Help to Watch}"; Flags: nowait postinstall
