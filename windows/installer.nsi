; Інсталятор без прав адміністратора:
;   makensis -DAPP=<тека із застосунком> -DOUT=<файл.exe> windows/installer.nsi
Unicode true
!include "MUI2.nsh"
!include "LogicLib.nsh"

!define NAME "Пошук релізів"
; Так застосунок звався до версії 1.10: від нього лишаються ярлики, а під час
; встановлення може бути відкрите старе вікно.
!define OLD_NAME "Пошук релізів"
; Теку, запис у реєстрі й назву .exe не змінюємо: за ними інсталятор знаходить
; уже встановлений застосунок.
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
!define MUI_PAGE_CUSTOMFUNCTION_PRE SkipOnUpdate
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "Ukrainian"

; Відкритий застосунок і його рушій тримають файли.
!macro CloseApp
  retry:
  FindWindow $0 "FLUTTER_RUNNER_WIN32_WINDOW" "${NAME}"
  ${If} $0 == 0
    FindWindow $0 "FLUTTER_RUNNER_WIN32_WINDOW" "${OLD_NAME}"
  ${EndIf}
  StrCmp $0 0 closed
  MessageBox MB_OKCANCEL|MB_ICONEXCLAMATION "Закрийте застосунок і натисніть OK." /SD IDCANCEL IDOK retry
  Abort
  closed:
!macroend

; Рушій закривається на кілька секунд пізніше за вікно. Запущений файл
; не відкривається для запису, тож до цієї миті нічого не змінюємо.
!macro WaitForExit FILE
  ${If} ${FileExists} "${FILE}"
    StrCpy $1 0
    ${Do}
      ClearErrors
      FileOpen $0 "${FILE}" a
      ${IfNot} ${Errors}
        FileClose $0
        ${ExitDo}
      ${EndIf}
      IntOp $1 $1 + 1
      ${If} $1 > 60
        MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "«${NAME}» ще працює або тека недоступна для запису:$\n${FILE}" /SD IDCANCEL IDRETRY +2
        Abort
        StrCpy $1 0
      ${EndIf}
      Sleep 500
    ${Loop}
  ${EndIf}
!macroend

; Теку застосунку, який оновлюється сам, передає lib/update/updater.dart.
; Вона може бути й не та, куди ставить інсталятор: архів розпаковують будь-куди.
Var Updating

Function .onInit
  ReadEnvStr $Updating TOLOKA_UPDATE
  ${If} $Updating == ""
    !insertmacro CloseApp
  ${Else}
    StrCpy $INSTDIR $Updating
    SetAutoClose true
  ${EndIf}
FunctionEnd

Function SkipOnUpdate
  ${If} $Updating != ""
    Abort
  ${EndIf}
FunctionEnd

Function .onInstSuccess
  ${If} $Updating != ""
    Exec '"$INSTDIR\toloka_client.exe"'
  ${EndIf}
FunctionEnd

Function un.onInit
  !insertmacro CloseApp
FunctionEnd

; Лише те, що поклав інсталятор: теку міг вибрати користувач (/D=).
!macro RemoveFiles
  Delete "$INSTDIR\*.dll"
  Delete "$INSTDIR\toloka_client.exe"
  ; Старі версії читали звідси ключ каталогу.
  Delete "$INSTDIR\tmdb.key"
  RMDir /r "$INSTDIR\data"
  RMDir /r "$INSTDIR\engine"
  Delete "$SMPROGRAMS\${OLD_NAME}.lnk"
  Delete "$DESKTOP\${OLD_NAME}.lnk"
!macroend

Section
  !insertmacro WaitForExit "$INSTDIR\toloka_client.exe"
  !insertmacro WaitForExit "$INSTDIR\engine\runtime\bin\javaw.exe"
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
  !insertmacro WaitForExit "$INSTDIR\toloka_client.exe"
  !insertmacro WaitForExit "$INSTDIR\engine\runtime\bin\javaw.exe"
  !insertmacro RemoveFiles
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\${NAME}.lnk"
  Delete "$DESKTOP\${NAME}.lnk"
  ; Завантажене відео буває на десятки гігабайтів. Обране й історія лишаються.
  RMDir /r "$LOCALAPPDATA\otantalum\toloka_client\engine"
  DeleteRegKey HKCU "${UNINSTALL}"
SectionEnd
