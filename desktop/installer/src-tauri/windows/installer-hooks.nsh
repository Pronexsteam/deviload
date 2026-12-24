!include "${__FILEDIR__}\locales\ru.nsh"
!include "${__FILEDIR__}\ask-once.nsh"

; Deviload installs for the current user without administrator rights, and so do its updates.
; A folder the user cannot write to (anything inside Program Files) used to fail halfway through
; the copy with a cryptic NSIS error, so the folder is checked before a single file is copied.
; The texts follow the installer language: Russian (1049), Spanish (1034), English otherwise.

!macro DEVILOAD_TEXT VAR EN RU ES
  StrCpy ${VAR} "${EN}"
  StrCmp $LANGUAGE 1049 0 +2
    StrCpy ${VAR} "${RU}"
  StrCmp $LANGUAGE 1034 0 +2
    StrCpy ${VAR} "${ES}"
!macroend

!macro NSIS_HOOK_PREINSTALL
  ClearErrors
  CreateDirectory "$INSTDIR"
  FileOpen $R0 "$INSTDIR\.deviload-write-test" w
  IfErrors 0 deviload_writable
    !insertmacro DEVILOAD_TEXT $R1 \
      "Deviload can't write to this folder:$\r$\n$INSTDIR$\r$\n$\r$\nIt needs administrator rights, like any folder inside Program Files, and Deviload installs and updates without them.$\r$\n$\r$\nRun the installer again and keep the suggested folder, or pick your own, for example D:\Apps\Deviload." \
      "${DEVILOAD_RU_0}" \
      "Deviload no puede escribir en esta carpeta:$\r$\n$INSTDIR$\r$\n$\r$\nNecesita permisos de administrador, como cualquier carpeta dentro de Program Files, y Deviload se instala y se actualiza sin ellos.$\r$\n$\r$\nVuelve a ejecutar el instalador y deja la carpeta sugerida, o elige otra, por ejemplo D:\Apps\Deviload."
    MessageBox MB_ICONSTOP|MB_OK "$R1" /SD IDOK
    Abort
  deviload_writable:
  FileClose $R0
  Delete "$INSTDIR\.deviload-write-test"

  ; Writable inside Program Files means the installer runs as administrator; updates will not.
  StrLen $R3 "$INSTDIR"
  StrCpy $R2 0
  deviload_scan:
    IntCmp $R2 $R3 deviload_checked 0 deviload_checked
    StrCpy $R4 "$INSTDIR" 13 $R2
    StrCmp $R4 "Program Files" deviload_program_files
    IntOp $R2 $R2 + 1
    Goto deviload_scan
  deviload_program_files:
    !insertmacro DEVILOAD_TEXT $R1 \
      "This folder is inside Program Files:$\r$\n$INSTDIR$\r$\n$\r$\nDeviload will install, but its automatic updates run without administrator rights and will not be able to replace it here.$\r$\n$\r$\nInstall here anyway? Choose No to stop and pick another folder." \
      "${DEVILOAD_RU_1}" \
      "Esta carpeta está dentro de Program Files:$\r$\n$INSTDIR$\r$\n$\r$\nDeviload se instalará, pero sus actualizaciones automáticas funcionan sin permisos de administrador y no podrán reemplazarlo aquí.$\r$\n$\r$\n¿Instalar aquí de todos modos? Elige No para detener la instalación y escoger otra carpeta."
    MessageBox MB_ICONEXCLAMATION|MB_YESNO "$R1" /SD IDYES IDYES deviload_checked
    Abort
  deviload_checked:

  ; The player's helper closes a moment after its window; its file is waited for, ten seconds at most.
  !insertmacro CheckIfAppIsRunning "${MAINBINARYNAME}.exe" "${PRODUCTNAME}"
  StrCpy $R2 0
  deviload_core_wait:
    IfFileExists "$INSTDIR\core\music-core.exe" 0 deviload_core_free
    ClearErrors
    FileOpen $R0 "$INSTDIR\core\music-core.exe" a
    IfErrors 0 deviload_core_closed
    IntOp $R2 $R2 + 1
    IntCmp $R2 40 deviload_core_free 0 deviload_core_free
    Sleep 250
    Goto deviload_core_wait
  deviload_core_closed:
    FileClose $R0
  deviload_core_free:

  ; One Deviload on the computer: the earlier one, here or in another folder, is taken away by its own uninstaller, quietly and as for an
  ; update, so the library, the settings and the downloads stay.
  ReadRegStr $R5 HKCU "${UNINSTKEY}" "InstallLocation"
  StrCpy $R6 $R5 1
  StrCmp $R6 '"' 0 +2
    StrCpy $R5 $R5 -1 1
  StrCmp $R5 "" deviload_old_gone
  IfFileExists "$R5\uninstall.exe" 0 deviload_old_gone
    DetailPrint "$R5"
    ExecWait '"$R5\uninstall.exe" /S /UPDATE _?=$R5'
    Delete "$R5\uninstall.exe"
    StrCmp $R5 $INSTDIR +2 0
      RMDir "$R5"
    SetOutPath $INSTDIR
  deviload_old_gone:
!macroend
