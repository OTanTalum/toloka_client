; Інсталятор без прав адміністратора:
;   makensis -DAPP=<тека із застосунком> -DOUT=<файл.exe> windows/installer.nsi
Unicode true
!include "MUI2.nsh"
!include "LogicLib.nsh"

!define NAME "Кінотолока"
; Так застосунок звався до версії 1.10: від нього лишаються ярлики, а під час
; встановлення може бути відкрите старе вікно.
!define OLD_NAME "Пошук релізів"
; Теку, запис у реєстрі й назву .exe не змінюємо: за ними інсталятор знаходить
; уже встановлений застосунок.
!define UNINSTALL "Software\Microsoft\Windows\CurrentVersion\Uninstall\toloka_client"

; Реліз складають на Linux, перевірку — на Windows.
!ifdef NSIS_WIN32_MAKENSIS
  !define FILES "${APP}\*"
!else
  !define FILES "${APP}/*"
!endif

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
; $2 = 1, якщо за 15 секунд файл так і не звільнився.
!macro WaitForExit FILE
  StrCpy $2 0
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
      ${If} $1 > 30
        StrCpy $2 1
        ${ExitDo}
      ${EndIf}
      Sleep 500
    ${Loop}
  ${EndIf}
!macroend

!define BUSY "«${NAME}» ще працює або тека недоступна для запису:$\n$INSTDIR$\n$\nЯкщо застосунок закрито, перезавантажте комп'ютер і спробуйте ще раз."

; Після збою Windows якийсь час тримає копію процесу, яку не завершує навіть
; Диспетчер завдань.
; Видалити чи перезаписати його файли не можна, а перейменувати можна, тож
; відсуваємо їх сюди. Тека зникає під час наступного оновлення.
!define OLD_FILES "$INSTDIR\.toloka_old"
Var Failed

; Переносить файли $R2 з теки $R0, разом із вкладеними теками, до $R1.
Function MoveFiles
  Push $0
  Push $1
  CreateDirectory "$R1"
  FindFirst $0 $1 "$R0\$R2"
  ${DoWhile} $1 != ""
    ${If} $1 == "."
    ${OrIf} $1 == ".."
      ; Пропускаємо.
    ${ElseIf} ${FileExists} "$R0\$1\*.*"
      Push $R0
      Push $R1
      StrCpy $R0 "$R0\$1"
      StrCpy $R1 "$R1\$1"
      Call MoveFiles
      Pop $R1
      Pop $R0
    ${Else}
      ClearErrors
      Rename "$R0\$1" "$R1\$1"
      ${If} ${Errors}
        StrCpy $Failed 1
      ${EndIf}
    ${EndIf}
    FindNext $0 $1
  ${Loop}
  FindClose $0
  Pop $1
  Pop $0
FunctionEnd

!macro MoveFiles FROM TO PATTERN
  ${If} ${FileExists} "${FROM}\*.*"
    StrCpy $R0 "${FROM}"
    StrCpy $R1 "${TO}"
    StrCpy $R2 "${PATTERN}"
    Call MoveFiles
  ${EndIf}
!macroend

; Або відсуває всі файли застосунку, або повертає їх на місце й ставить $Failed.
Function MoveAside
  StrCpy $3 1
  ${DoWhile} ${FileExists} "${OLD_FILES}\$3\*.*"
    IntOp $3 $3 + 1
  ${Loop}
  StrCpy $3 "${OLD_FILES}\$3"
  StrCpy $Failed 0
  !insertmacro MoveFiles "$INSTDIR" "$3" "toloka_client.exe"
  !insertmacro MoveFiles "$INSTDIR" "$3" "*.dll"
  !insertmacro MoveFiles "$INSTDIR\data" "$3\data" "*.*"
  !insertmacro MoveFiles "$INSTDIR\engine" "$3\engine" "*.*"
  ${If} $Failed != 0
    !insertmacro MoveFiles "$3" "$INSTDIR" "*.*"
    RMDir /r "${OLD_FILES}"
    StrCpy $Failed 1
  ${EndIf}
FunctionEnd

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
  RMDir /r "${OLD_FILES}"
  ${Do}
    !insertmacro WaitForExit "$INSTDIR\toloka_client.exe"
    ${If} $2 == 0
      !insertmacro WaitForExit "$INSTDIR\engine\runtime\bin\javaw.exe"
    ${EndIf}
    ${If} $2 == 0
      ${ExitDo}
    ${EndIf}
    Call MoveAside
    ${If} $Failed == 0
      ${ExitDo}
    ${EndIf}
    MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "${BUSY}" /SD IDCANCEL IDRETRY +2
    Abort
  ${Loop}
  !insertmacro RemoveFiles
  SetOutPath "$INSTDIR"
  File /r "${FILES}"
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
  ${Do}
    !insertmacro WaitForExit "$INSTDIR\toloka_client.exe"
    ${If} $2 == 0
      !insertmacro WaitForExit "$INSTDIR\engine\runtime\bin\javaw.exe"
    ${EndIf}
    ${If} $2 == 0
      ${ExitDo}
    ${EndIf}
    MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "${BUSY}" /SD IDCANCEL IDRETRY +2
    Abort
  ${Loop}
  RMDir /r "${OLD_FILES}"
  !insertmacro RemoveFiles
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\${NAME}.lnk"
  Delete "$DESKTOP\${NAME}.lnk"
  ; Завантажене відео буває на десятки гігабайтів. Обране й історія лишаються.
  RMDir /r "$LOCALAPPDATA\otantalum\toloka_client\engine"
  DeleteRegKey HKCU "${UNINSTALL}"
SectionEnd
