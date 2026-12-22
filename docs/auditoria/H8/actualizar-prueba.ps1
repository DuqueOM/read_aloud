# Actualizar, volver atras y desinstalar con los instaladores de prueba de
# instalador_prueba.py: en silencio, en su carpeta y con ajustes sinteticos. No
# descarga nada: las voces y el traductor se siembran de una copia portatil.
#   Work  carpeta de salida de instalador_prueba.py    Seed  read_aloud_piper de esa copia
# Los ajustes, los terminos propios y las voces deben quedar iguales.
#
# Al desinstalar corre el codigo del ultimo instalador que se paso (Inno Setup
# guarda uno por instalacion y usa el mas reciente de su misma version), asi que
# se prueban los dos: el nuevo conserva los datos y quita lo descargado; el
# antiguo (hasta la 1.11.0-rc.12) borra todo en silencio. Lo dice su registro.
# Desde que cambio el desinstalador, este ensayo no se ha vuelto a ejecutar.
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
$mia="$app\read_aloud_piper\voices\agregada_a_mano.onnx"
function Quita($que){
  Set-Content $mia 'mia' -Encoding ASCII; $s=Huella
  $p=Start-Process "$app\unins000.exe" -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',"/LOG=$b\$que.log" -PassThru; $null=$p.Handle; $p.WaitForExit()
  # El desinstalador sigue en un segundo proceso: se espera a que se quite solo.
  foreach($i in 1..150){ if(!(Test-Path "$app\unins000.exe")){break}; Start-Sleep -Milliseconds 200 }; Start-Sleep 1
  $nuevo=[bool](Select-String -LiteralPath "$b\$que.log" -SimpleMatch 'Read Aloud: se conservan los datos' -EA SilentlyContinue)
  "$que`: codigo $($p.ExitCode), desinstalador $(if($nuevo){'nuevo'}else{'antiguo'})"
  $datos="$app\read_aloud_piper\runtime\ajustes.json","$app\config\settings.psd1","$app\config\settings.local.psd1","$app\config\terms_es.local.tsv",$mia
  $faltan=@($datos|Where-Object{!(Test-Path $_)}); $h=Huella
  $distintos=@('ajustes.json','settings.psd1','settings.local.psd1'|Where-Object{$s[$_] -ne $h[$_]})
  $quedan=@("$app\read_aloud_piper\bin","$app\read_aloud_piper\voices\es_MX-claude-high.onnx","$app\read_aloud_piper\traduccion\translateLocally\translateLocally.exe","$app\read_aloud_daemon.ps1"|Where-Object{Test-Path $_})
  if($nuevo){ "  datos: $(if($faltan.Count+$distintos.Count){"FALLA, faltan $($faltan -join ', '); cambian $($distintos -join ', ')"}else{'se conservan'}); componentes: $(if($quedan.Count){"FALLA, quedan $($quedan -join ', ')"}else{'retirados'})" }
  else { "  esperado en el antiguo: borra los datos. Faltan $($faltan.Count) de $($datos.Count)" } }
Go "$b\src-$New\dist\ReadAloud-Setup-$New.exe" 'otra-vez'; Quita 'desinstalar-nuevo'
# Desinstalar quito las voces: se siembran otra vez para no descargarlas.
Copy-Item "$src\*" "$app\read_aloud_piper" -Recurse -Force
Go "$b\src-$New\dist\ReadAloud-Setup-$New.exe" 'reinstalar'; Go "$b\src-$Old\dist\ReadAloud-Setup-$Old.exe" 'volver'; Quita 'desinstalar-antiguo'
"menu: $(Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\RA prueba"); registro: $(Test-Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{7C0E51AA-0000-4111-8222-LECTORPRUEBA}_is1')"
'FIN'
