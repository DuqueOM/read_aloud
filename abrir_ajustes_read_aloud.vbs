' Abre los ajustes de Yomika-Voice sin leer nada: arranca el programa si no esta
' abierto y le pide la ventana de ajustes. Es lo que abre el acceso directo del
' escritorio. La ventana se queda hasta que la cierras; Yomika-Voice sigue activo
' hasta que lo cierras con "Cerrar Yomika-Voice".
Set fso = CreateObject("Scripting.FileSystemObject")
carpeta = fso.GetParentFolderName(WScript.ScriptFullName)

' Si ya esta abierto, la orden va directa a su tuberia y la ventana sale sin
' esperar a que arranque PowerShell. El nombre se lee del programa para que una
' copia de prueba nunca le hable al lector de siempre.
On Error Resume Next
Set nucleo = fso.OpenTextFile(carpeta & "\lib\ReadAloud.Core.ps1", 1)
texto = nucleo.ReadAll
nucleo.Close
Set regla = New RegExp
regla.Pattern = "PipeName\s*=\s*'(read_aloud_pipe\w*)'"
Set nombres = regla.Execute(texto)
If Err.Number = 0 And nombres.Count = 1 Then
    ' cmd, y no fso: FileSystemObject no sabe escribir en una tuberia.
    CreateObject("WScript.Shell").Run "cmd.exe /d /c echo {""cmd"":""settings""}>\\.\pipe\" & nombres(0).SubMatches(0), 0, False
End If
On Error GoTo 0

' Siempre: confirma que la ventana salio, y si no, lo arranca o avisa.
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File """ & carpeta & "\read_aloud.ps1"" -ShowSettings", 0, False
