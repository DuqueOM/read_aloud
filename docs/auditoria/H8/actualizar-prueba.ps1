# Actualizar, volver atras y desinstalar con los instaladores de prueba de
# instalador_prueba.py: en silencio, en su carpeta y con ajustes sinteticos. No
# descarga nada: las voces y el traductor se siembran de una copia portatil.
#   Work  carpeta de salida de instalador_prueba.py    Seed  read_aloud_piper de esa copia
# Los ajustes, los terminos propios y las voces deben quedar iguales.
param([Parameter(Mandatory)][string]$Work, [Parameter(Mandatory)][string]$Seed, [Parameter(Mandatory)][string]$Old, [Parameter(Mandatory)][string]$New)
$ErrorActionPreference = 'Stop'
$b=$Work; $app="$b\app"; $src=$Seed; $pip='\\.\pipe\read_aloud_pipe_instalador'
function Go($exe,$que){ $r=[Diagnostics.Stopwatch]::StartNew(); $p=Start-Process $exe -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',"/LOG=$b\$que.log","/DIR=$app",'/COMPONENTS=lang_es,lang_en','/TASKS=""' -PassThru; $null=$p.Handle; $p.WaitForExit(); "$que`: codigo $($p.ExitCode) en $([int]$r.Elapsed.TotalSeconds) s, VERSION $((Get-Content "$app\VERSION" -EA SilentlyContinue) -join '')" }
function Huella { $h=@{}; foreach($f in "$app\read_aloud_piper\runtime\ajustes.json","$app\read_aloud_piper\runtime\player.json","$app\config\settings.psd1","$app\config\settings.local.psd1","$app\config\terms_es.local.tsv"){ $h[(Split-Path $f -Leaf)]=$(if(Test-Path $f){(Get-FileHash $f).Hash.Substring(0,10)}else{'falta'}) }; foreach($v in Get-ChildItem "$app\read_aloud_piper\voices" -File){ $h[$v.Name]="$($v.Length)" }; $h }
function Dif($a,$c){ $x=@($a.Keys|Where-Object{$a[$_] -ne $c[$_]}); if($x.Count){"cambian: $($x -join ', ')"}else{"iguales los $($a.Count) archivos de datos"} }
function Ajuste { $o=& powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ". '$app\lib\ReadAloud.Core.ps1'; `$s=Get-ReadAloudSettings -Paths (Get-ReadAloudPaths); 'acento {0}, pausa {1}, perfil {2}, anticipada {3}, caracteres {4}' -f `$s.Accent,`$s.SentenceSilence,`$s.DeviceProfile,`$s.ReadAhead,`$s.MaxTmpAgeHours" 2>&1; "ajustes leidos: $o" }
# Mirar si la tuberia existe la ocupa un instante: preguntar una sola vez por vuelta.
function Espera([bool]$Hay){ $r=[Diagnostics.Stopwatch]::StartNew(); while($r.Elapsed.TotalSeconds -lt 40){ if((Test-Path $pip) -eq $Hay){ return '{0:N1} s' -f $r.Elapsed.TotalSeconds }; Start-Sleep -Milliseconds 300 }; return 'NO' }
function Abre { & "$env:SystemRoot\System32\wscript.exe" //B "$app\iniciar_read_aloud.vbs"; $x=Espera $true; Start-Sleep 2
  Start-Process "$env:SystemRoot\System32\wscript.exe" -ArgumentList '//B',"`"$app\cerrar_read_aloud.vbs`"" -Wait; Start-Sleep 2; $y=Espera $false
  $e=@(Select-String -LiteralPath "$app\read_aloud_piper\runtime\daemon.log" -Pattern 'Error no controlado|Fallo ' -EA SilentlyContinue).Count; "abre: $x, cierra: $y, errores en el registro $e" }
if(Test-Path $app){throw 'ya hay una carpeta app'}
[void](mkdir "$app\read_aloud_piper"); Copy-Item "$src\*" "$app\read_aloud_piper" -Recurse; Remove-Item "$app\read_aloud_piper\runtime\*","$app\read_aloud_piper\tmp\*" -Recurse -Force -Confirm:$false
Go "$b\src-$Old\dist\ReadAloud-Setup-$Old.exe" 'instalar'
@{Accent='teal';SentenceSilence=0.4;Theme='light'}|ConvertTo-Json|Set-Content "$app\read_aloud_piper\runtime\ajustes.json" -Encoding UTF8
@{Speed=1.2;Volume=0.0;TextPanel=$true}|ConvertTo-Json|Set-Content "$app\read_aloud_piper\runtime\player.json" -Encoding UTF8
Set-Content "$app\config\settings.local.psd1" '@{ MaxTmpAgeHours = 7 }' -Encoding UTF8; Set-Content "$app\config\terms_es.local.tsv" "prueba`tpru eba" -Encoding UTF8
Ajuste; Abre; $a=Huella
Go "$b\src-$New\dist\ReadAloud-Setup-$New.exe" 'actualizar'; Dif $a (Huella); Ajuste; Abre
$j=Get-Content "$app\read_aloud_piper\runtime\ajustes.json" -Raw|ConvertFrom-Json; $j|Add-Member DeviceProfile 'limited' -Force; $j|Add-Member ReadAhead 'demand' -Force; $j|ConvertTo-Json|Set-Content "$app\read_aloud_piper\runtime\ajustes.json" -Encoding UTF8; Ajuste; $n=Huella
Go "$b\src-$Old\dist\ReadAloud-Setup-$Old.exe" 'vuelta'; Dif $n (Huella); Ajuste; Abre
$p=Start-Process "$app\unins000.exe" -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES' -Wait -PassThru; Start-Sleep 3; "desinstalar: codigo $($p.ExitCode); quedan los datos: $(Test-Path "$app\read_aloud_piper\runtime\ajustes.json"), voces $(@(Get-ChildItem "$app\read_aloud_piper\voices" -Filter *.onnx -EA SilentlyContinue).Count)"
"carpeta: $(@(Get-ChildItem $app -Recurse -File -EA SilentlyContinue).Count) archivos; menu: $(Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\RA prueba"); registro: $(Test-Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{7C0E51AA-0000-4111-8222-LECTORPRUEBA}_is1')"
'FIN'
