; Інсталятор без прав адміністратора:
;   makensis -DAPP=<тека із застосунком> -DOUT=<файл.exe> windows/installer.nsi
Unicode true
!include "MUI2.nsh"

!define NAME "Пошук релізів"
!define UNINSTALL "Software\Microsoft\Windows\CurrentVersion\Uninstall\toloka_client"

Name "${NAME}"
OutFile "${OUT}"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\toloka_client"
SetCompressor /SOLID lzma

!define MUI_ICON "runner\resources\app_icon.ico"
!define MUI_UNICON "runner\resources\app_icon.ico"
!define MUI_FINISHPAGE_RUN "$INSTDIR\toloka_client.exe"
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "Ukrainian"

; Відкритий застосунок і його рушій тримають файли.
!macro CloseApp
  retry:
  FindWindow $0 "FLUTTER_RUNNER_WIN32_WINDOW" "${NAME}"
  StrCmp $0 0 closed
  MessageBox MB_OKCANCEL|MB_ICONEXCLAMATION "Закрийте «${NAME}» і натисніть OK." /SD IDCANCEL IDOK retry
  Abort
  closed:
!macroend

Function .onInit
  !insertmacro CloseApp
FunctionEnd

Function un.onInit
  !insertmacro CloseApp
FunctionEnd

; Лише те, що поклав інсталятор: теку міг вибрати користувач (/D=).
!macro RemoveFiles
  Delete "$INSTDIR\*.dll"
  Delete "$INSTDIR\toloka_client.exe"
  Delete "$INSTDIR\tmdb.key"
  RMDir /r "$INSTDIR\data"
  RMDir /r "$INSTDIR\engine"
!macroend

Section
  ; Рушій закривається на кілька секунд пізніше за вікно.
  Sleep 1500
  !insertmacro RemoveFiles
  SetOutPath "$INSTDIR"
  File /r "${APP}/*"
  WriteUninstaller "$INSTDIR\uninstall.exe"
  CreateShortcut "$SMPROGRAMS\${NAME}.lnk" "$INSTDIR\toloka_client.exe"
  CreateShortcut "$DESKTOP\${NAME}.lnk" "$INSTDIR\toloka_client.exe"
  WriteRegStr HKCU "${UNINSTALL}" "DisplayName" "${NAME}"
  WriteRegStr HKCU "${UNINSTALL}" "DisplayIcon" "$INSTDIR\toloka_client.exe"
  WriteRegStr HKCU "${UNINSTALL}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegDWORD HKCU "${UNINSTALL}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  Sleep 1500
  !insertmacro RemoveFiles
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\${NAME}.lnk"
  Delete "$DESKTOP\${NAME}.lnk"
  ; Завантажене відео буває на десятки гігабайтів. Обране й історія лишаються.
  RMDir /r "$LOCALAPPDATA\otantalum\toloka_client\engine"
  DeleteRegKey HKCU "${UNINSTALL}"
SectionEnd
