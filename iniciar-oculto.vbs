' Lanza motor-mysql.ps1 sin ventana visible: un vigilante para MySQL y otro para Apache
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
Set sh = CreateObject("WScript.Shell")
cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & dir & "\motor-mysql.ps1"""
sh.Run cmd, 0, False
sh.Run cmd & " -Proceso httpd", 0, False
