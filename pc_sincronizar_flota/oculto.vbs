' Corre la sincronizacion sin abrir ninguna ventana (la usa la tarea programada).
Set sh = CreateObject("WScript.Shell")
d = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & d & "\sincronizar_flota.ps1""", 0, False
