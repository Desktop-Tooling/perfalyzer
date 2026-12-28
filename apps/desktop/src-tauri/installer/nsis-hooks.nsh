; OpenShellOrg CLI Shim hook for Perfalyzer NSIS installer (SH-n compliant).
; Tauri provides MUI_ICON from tauri.conf.json bundle.icon.
; Registers `%USERPROFILE%\.local\bin\perfalyzer.cmd` without mutating Windows PATH.

!macro NSIS_HOOK_POSTINSTALL
  ReadEnvStr $R0 "USERPROFILE"
  StrCmp $R0 "" skip_shim_install
  CreateDirectory "$R0\.local\bin"
  FileOpen $R1 "$R0\.local\bin\perfalyzer.cmd" w
  IfErrors skip_shim_install
  FileWrite $R1 "@echo off$\r$\n"
  FileWrite $R1 "$\"$INSTDIR\bin\perfalyzer.exe$\" %*$\r$\n"
  FileClose $R1
  skip_shim_install:
!macroend

!macro NSIS_HOOK_POSTUNINSTALL
  ReadEnvStr $R0 "USERPROFILE"
  StrCmp $R0 "" skip_shim_uninstall
  Delete "$R0\.local\bin\perfalyzer.cmd"
  skip_shim_uninstall:
!macroend
