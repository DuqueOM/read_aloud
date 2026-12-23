; Instalador de Yomika-Voice (Inno Setup 6).
;
; Lo construye el CI al publicar un release (.github/workflows/release.yml), o
; a mano:
;
;     ISCC.exe /DVersion=1.2.0 instalador\read_aloud.iss
;
; Queda en dist\Yomika-Voice-Setup-<version>.exe. Se instala solo para el usuario,
; en %LOCALAPPDATA%\Programs\Yomika-Voice, sin pedir permisos de administrador.
; Hasta la 1.11 se llamaba Read Aloud: con el mismo AppId, una instalacion
; anterior se actualiza en su carpeta, con sus voces y ajustes (ADR 0024).
; Los binarios de Piper, las voces, la traduccion y el diccionario no van
; dentro: los baja setup.ps1 durante la instalacion, igual que al instalar desde
; el repositorio (la traduccion y el diccionario, segun las tareas que se
; marquen; ver config\traduccion.psd1 y config\idiomas.psd1).
;
; Guardado en UTF-8 con BOM, que Inno Setup entiende (los acentos de los textos).

#ifndef Version
  #define Version "0.0.0-dev"
#endif

[Setup]
AppId={{2F89964E-7048-4278-8544-F7E83EDEB78F}
AppName=Yomika-Voice
AppVersion={#Version}
AppVerName=Yomika-Voice {#Version}
AppPublisher=DuqueOM
AppPublisherURL=https://github.com/DuqueOM/yomika-voice
AppSupportURL=https://github.com/DuqueOM/yomika-voice/issues
AppUpdatesURL=https://github.com/DuqueOM/yomika-voice/releases
DefaultDirName={localappdata}\Programs\Yomika-Voice
DefaultGroupName=Yomika-Voice
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
LicenseFile=..\LICENSE
OutputDir=..\dist
OutputBaseFilename=Yomika-Voice-Setup-{#Version}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName=Yomika-Voice
UninstallDisplayIcon={app}\iconos\yomika-voice.ico
SetupIconFile=..\iconos\yomika-voice.ico
CloseApplications=no

[Languages]
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[Messages]
; La pagina de componentes del asistente es la de los idiomas (ADR 0018).
es.WizardSelectComponents=Idiomas
en.WizardSelectComponents=Languages
es.SelectComponentsDesc=Elige los idiomas que Yomika-Voice lee, traduce y busca en el diccionario.
en.SelectComponentsDesc=Choose the languages Yomika-Voice reads, translates and looks up.
es.SelectComponentsLabel2=Puedes agregar o quitar idiomas después en Ajustes > Idiomas. El idioma principal es el de este asistente (se cambia en Ajustes).%n%nLa traducción y el diccionario de cada idioma se bajan solo si sus tareas están marcadas (página siguiente).
en.SelectComponentsLabel2=You can add or remove languages later in Settings > Languages. The main language is the one of this wizard (you can change it in Settings).%n%nThe translation and the dictionary of each language are downloaded only if their tasks are checked (next page).

[CustomMessages]
; Los tamanos de las casillas de idiomas salen de config\idiomas.psd1; la
; prueba tests\Instalador.Idiomas.Tests.ps1 falla si no coinciden.
es.TipoElegido=Personalizada
en.TipoElegido=Custom
es.LangEs=Español (siempre): voz de 63 MB
en.LangEs=Spanish (always): 63 MB voice
es.LangEn=English: voz de 114 MB
en.LangEn=English: 114 MB voice
es.LangFr=Français (demo, sin revisar por hablantes): voz 63 MB, traducción 52 MB, diccionario 12 MB
en.LangFr=Français (demo, not reviewed by speakers): voice 63 MB, translation 52 MB, dictionary 12 MB
es.LangDe=Deutsch (demo, sin revisar por hablantes): voz 114 MB, traducción 51 MB, diccionario 24 MB
en.LangDe=Deutsch (demo, not reviewed by speakers): voice 114 MB, translation 51 MB, dictionary 24 MB
es.LangPt=Português (demo, sin revisar por hablantes): voz 63 MB, traducción 51 MB, diccionario 4 MB
en.LangPt=Português (demo, not reviewed by speakers): voice 63 MB, translation 51 MB, dictionary 4 MB
es.LangIt=Italiano (demo, sin revisar por hablantes): voz 64 MB, traducción 53 MB, diccionario 5 MB
en.LangIt=Italiano (demo, not reviewed by speakers): voice 64 MB, translation 53 MB, dictionary 5 MB
es.TaskAutostart=Iniciar Yomika-Voice al encender el equipo (recomendado)
en.TaskAutostart=Start Yomika-Voice when I sign in (recommended)
es.TaskDesktop=Crear un acceso directo en el escritorio que abre los ajustes
en.TaskDesktop=Create a desktop shortcut that opens the settings
es.IconSettings=Ajustes de Yomika-Voice
en.IconSettings=Yomika-Voice settings
es.IconClose=Cerrar Yomika-Voice
en.IconClose=Close Yomika-Voice
es.IconVoices=Instalar o reparar las voces
es.IconUninstall=Desinstalar Yomika-Voice
en.IconUninstall=Uninstall Yomika-Voice
es.KeepData=Se quitó Yomika-Voice.%n%n¿Quieres conservar tus datos por si lo instalas de nuevo? Son tus ajustes, tu historial, tu diccionario de pronunciación y las voces, modelos o diccionarios que hayas agregado a mano. Si respondes No, se borran.
en.KeepData=Yomika-Voice was removed.%n%nDo you want to keep your data in case you install it again? That is your settings, your history, your pronunciation dictionary and any voices, models or dictionaries you added by hand. If you answer No, they are deleted.
en.IconVoices=Install or repair the voices
es.StatusVoices=Descargando el motor de voz, las voces, y la traducción y el diccionario que elegiste. Puede tardar unos minutos...
en.StatusVoices=Downloading the voice engine, the voices, and the translation and dictionary you chose. This can take a few minutes...
es.VoicesFailed=No se pudieron descargar el motor de voz y las voces (suele ser la conexión a internet, un firewall o un antivirus).%n%nYomika-Voice queda instalado: abre «Instalar o reparar las voces» en el menú Inicio para reintentar, o te lo ofrecerá la primera vez que lo abras. El detalle queda en read_aloud_piper\runtime\setup.log.
en.VoicesFailed=The voice engine and voices could not be downloaded (usually the internet connection, a firewall or an antivirus).%n%nYomika-Voice is installed: open "Install or repair the voices" in the Start menu to retry, or it will offer to do it the first time you open it. The details are in read_aloud_piper\runtime\setup.log.
; La prueba de la voz fallo (los archivos se bajaron): setup.ps1 deja en el
; archivo de avance error_tipo=prueba, la voz y la causa en codigo.
es.VoiceTestFailed=Falló la prueba de la voz: Yomika-Voice no pudo generar audio en este equipo.%n%nVoz: %1%nMotivo: %2%n%nYomika-Voice queda instalado: abre «Instalar o reparar las voces» en el menú Inicio para reintentar. El detalle queda en read_aloud_piper\runtime\setup.log.
en.VoiceTestFailed=The voice test failed: Yomika-Voice could not generate audio on this computer.%n%nVoice: %1%nReason: %2%n%nYomika-Voice is installed: open "Install or repair the voices" in the Start menu to try again. The details are in read_aloud_piper\runtime\setup.log.
es.Cause_no_piper=no está piper.exe, el motor de voz (puede haberlo quitado el antivirus)
en.Cause_no_piper=piper.exe, the voice engine, is missing (an antivirus may have removed it)
es.Cause_no_voz=faltan los archivos de la voz
en.Cause_no_voz=the voice files are missing
es.Cause_no_arranca=Windows no dejó abrir piper.exe (puede bloquearlo el antivirus o una norma del equipo)
en.Cause_no_arranca=Windows did not let piper.exe start (an antivirus or a company policy may be blocking it)
es.Cause_se_cerro=piper.exe se cerró sin generar el audio (código %1)
en.Cause_se_cerro=piper.exe closed without generating audio (code %1)
es.Cause_sin_audio=piper.exe respondió, pero no generó audio
en.Cause_sin_audio=piper.exe answered but generated no audio
es.Cause_tiempo=piper.exe no respondió a tiempo (el equipo va muy lento o algo lo frena)
en.Cause_tiempo=piper.exe did not answer in time (the computer is very slow or something is holding it)
es.Cause_otro=error inesperado durante la prueba
en.Cause_otro=unexpected error during the test
es.CauseDetail=Detalle: %1
en.CauseDetail=Detail: %1
es.CauseVc=Falta Microsoft Visual C++, que piper.exe necesita: instálalo desde https://aka.ms/vs/17/release/vc_redist.x64.exe y vuelve a intentarlo.
en.CauseVc=Microsoft Visual C++, which piper.exe needs, is missing: install it from https://aka.ms/vs/17/release/vc_redist.x64.exe and try again.
es.SilentNoVc=Falta Microsoft Visual C++ y una instalación silenciosa no puede pedir permiso para instalarlo. No se cambió nada. Instálalo desde https://aka.ms/vs/17/release/vc_redist.x64.exe, o abre este instalador sin /SILENT.
en.SilentNoVc=Microsoft Visual C++ is missing and a silent installation cannot ask for permission to install it. Nothing was changed. Install it from https://aka.ms/vs/17/release/vc_redist.x64.exe, or run this installer without /SILENT.
es.SettingsRecovery=No se pudo devolver settings.psd1 a su carpeta. Tu copia está en:%n%1
en.SettingsRecovery=Could not put settings.psd1 back in its folder. Your copy is in:%n%1
es.BackupFailed=No se pudo guardar una copia de %1, así que no se desinstaló nada. Cierra el programa que lo tenga abierto o libera espacio, y vuelve a intentarlo.
en.BackupFailed=Could not save a copy of %1, so nothing was uninstalled. Close the program that has it open or free some space, and try again.
es.BackupFailedSetup=No se pudo guardar una copia de %1, así que no se instaló nada. Cierra el programa que lo tenga abierto o libera espacio, y vuelve a intentarlo.
en.BackupFailedSetup=Could not save a copy of %1, so nothing was installed. Close the program that has it open or free some space, and try again.
es.LockedLeft=Algunos archivos de Yomika-Voice estaban en uso y no se pudieron borrar. Reinicia el equipo y borra a mano lo que quede en read_aloud_piper\bin y read_aloud_piper\traduccion. Tus datos están en config y read_aloud_piper\runtime.
en.LockedLeft=Some Yomika-Voice files were in use and could not be deleted. Restart the computer and delete by hand what is left in read_aloud_piper\bin and read_aloud_piper\traduccion. Your data is in config and read_aloud_piper\runtime.
es.RunNow=Iniciar Yomika-Voice ahora
en.RunNow=Start Yomika-Voice now
es.GroupTranslation=Traducción rápida entre los idiomas elegidos, sin conexión (Ctrl+Alt+T):
en.GroupTranslation=Quick translation between the chosen languages, offline (Ctrl+Alt+T):
es.TaskTransBasic=Básica: Bergamot de Mozilla (licencia MPL 2.0), 112 MB
en.TaskTransBasic=Basic: Bergamot by Mozilla (MPL 2.0 license), 112 MB
es.TaskTransHigh=Mejor calidad: Hy-MT2 1.8B de Tencent (licencia Apache 2.0, huggingface.co/tencent/Hy-MT2-1.8B-GGUF), 1,17 GB
en.TaskTransHigh=Better quality: Hy-MT2 1.8B by Tencent (Apache 2.0 license, huggingface.co/tencent/Hy-MT2-1.8B-GGUF), 1.17 GB
es.TaskTransHighNo=Mejor calidad: Hy-MT2 1.8B (1,17 GB). No recomendada en este equipo: %1
en.TaskTransHighNo=Better quality: Hy-MT2 1.8B (1.17 GB). Not recommended on this computer: %1
es.NoHighRam=tiene %1 GB de RAM y hacen falta 12
en.NoHighRam=it has %1 GB of RAM and it needs 12
es.NoHighAvx2=el procesador no tiene AVX2
en.NoHighAvx2=the processor does not have AVX2
es.TaskTrans7B=La mejor para la tarjeta gráfica: Hy-MT2 7B (licencia Apache 2.0, huggingface.co/tencent/Hy-MT2-7B-GGUF), 4,6 GB
en.TaskTrans7B=The best one for the graphics card: Hy-MT2 7B (Apache 2.0 license, huggingface.co/tencent/Hy-MT2-7B-GGUF), 4.6 GB
es.GroupKokoro=Voz natural para equipos sin tarjeta gráfica (español e inglés):
en.GroupKokoro=Natural voice for computers without a graphics card (Spanish and English):
es.TaskKokoro=Kokoro (licencia Apache 2.0, huggingface.co/csukuangfj/kokoro-multi-lang-v1_0), 354 MB. Se mide este equipo: si no la genera con holgura, se queda Piper
en.TaskKokoro=Kokoro (Apache 2.0 license, huggingface.co/csukuangfj/kokoro-multi-lang-v1_0), 354 MB. This computer is measured: if it cannot run it comfortably, Piper stays
es.TaskMeasure=Medir este equipo al terminar, para elegir mejor el traductor (uno o dos minutos)
en.TaskMeasure=Measure this computer at the end, to choose the translator better (one or two minutes)
es.TranslationFailed=La lectura quedó lista, pero alguna parte de la traducción o del diccionario no se pudo instalar.%n%nAbre «Instalar o reparar las voces» en el menú Inicio para reintentar. El detalle queda en read_aloud_piper\runtime\setup.log.
en.TranslationFailed=Reading is ready, but some part of the translation or the dictionary could not be installed.%n%nOpen "Install or repair the voices" in the Start menu to retry. The details are in read_aloud_piper\runtime\setup.log.
es.GroupDictionary=Diccionario en el panel de texto, sin conexión (Ctrl+clic en una palabra):
en.GroupDictionary=Dictionary in the text panel, offline (Ctrl+click a word):
es.TaskDictionary=Diccionario: Open English WordNet (licencia CC BY 4.0) y WikDict (licencia CC BY-SA 4.0), 15 MB
en.TaskDictionary=Dictionary: Open English WordNet (CC BY 4.0 license) and WikDict (CC BY-SA 4.0 license), 15 MB
; La pagina de avance mientras setup.ps1 corre sin consola. Los pasos son los
; codigos que escribe setup.ps1 en el archivo de avance (lib\ReadAloud.Setup.ps1).
es.ProgressTitle=Instalando las voces, la traducción y el diccionario
en.ProgressTitle=Installing the voices, the translation and the dictionary
es.ProgressSubtitle=No hace falta hacer nada; puede tardar varios minutos.
en.ProgressSubtitle=You don't need to do anything; this can take several minutes.
es.ProgressStarting=Empezando...
en.ProgressStarting=Starting...
es.StepOf=Paso %1 de %2: %3
en.StepOf=Step %1 of %2: %3
es.Step_motor=descargando el motor de voz (Piper)
en.Step_motor=downloading the voice engine (Piper)
es.Step_voz_es=descargando la voz en español
en.Step_voz_es=downloading the Spanish voice
es.Step_voz_en=descargando la voz en inglés
en.Step_voz_en=downloading the English voice
es.Step_voz_fr=descargando la voz en francés (demo)
en.Step_voz_fr=downloading the French voice (demo)
es.Step_voz_de=descargando la voz en alemán (demo)
en.Step_voz_de=downloading the German voice (demo)
es.Step_voz_pt=descargando la voz en portugués (demo)
en.Step_voz_pt=downloading the Portuguese voice (demo)
es.Step_voz_it=descargando la voz en italiano (demo)
en.Step_voz_it=downloading the Italian voice (demo)
es.Step_quitar_idioma=quitando el idioma
en.Step_quitar_idioma=removing the language
es.Step_vcredist=comprobando Visual C++ (si falta, Windows pide permiso para instalarlo)
en.Step_vcredist=checking Visual C++ (if it is missing, Windows asks for permission to install it)
es.Step_prueba=probando las voces y midiendo su velocidad en este equipo
en.Step_prueba=testing the voices and measuring their speed on this computer
es.Step_kokoro=descargando la voz natural (Kokoro) y midiéndola en este equipo
en.Step_kokoro=downloading the natural voice (Kokoro) and measuring it on this computer
es.Step_motor_reparar=la prueba falló: instalando de nuevo el motor de voz
en.Step_motor_reparar=the test failed: installing the voice engine again
es.Step_voz_rapida=este equipo genera una voz más despacio de lo que dura su audio: descargando una más rápida
en.Step_voz_rapida=this computer makes a voice slower than its audio plays: downloading a faster one
es.Step_voz_alta=preparando una voz
en.Step_voz_alta=setting up a voice
es.Step_trad_basica=descargando y probando la traducción básica (Bergamot)
en.Step_trad_basica=downloading and testing the basic translation (Bergamot)
es.Step_trad_alta=descargando la traducción de mejor calidad (Hy-MT2 1.8B)
en.Step_trad_alta=downloading the better quality translation (Hy-MT2 1.8B)
es.Step_trad_7b=descargando Hy-MT2 7B para la tarjeta gráfica
en.Step_trad_7b=downloading Hy-MT2 7B for the graphics card
es.Step_diccionario=descargando el diccionario
en.Step_diccionario=downloading the dictionary
es.Step_indice=preparando el índice español-inglés del diccionario
en.Step_indice=preparing the Spanish-English index of the dictionary
es.Step_indice_armar=armando el índice español-inglés en este equipo (en un equipo lento, varios minutos)
en.Step_indice_armar=building the Spanish-English index on this computer (several minutes on a slow computer)
es.StepMeasure=Midiendo este equipo para elegir el traductor (uno o dos minutos)
en.StepMeasure=Measuring this computer to choose the translator (one or two minutes)
es.Downloaded=%1 MB de %2 MB
en.Downloaded=%1 MB of %2 MB
es.Elapsed=Este paso lleva %1. En total, %2.
en.Elapsed=This step: %1. Total: %2.
es.TimeSeconds=%1 s
en.TimeSeconds=%1 s
es.TimeMinutes=%1 min %2 s
en.TimeMinutes=%1 min %2 s
es.FailReason=Motivo: %1
en.FailReason=Reason: %1

[Types]
Name: "custom"; Description: "{cm:TipoElegido}"; Flags: iscustom

; Los idiomas (ADR 0018): el español fijo, el inglés marcado y los demo
; desmarcados. Al actualizar no se preguntan (se cambian en Ajustes).
[Components]
Name: "lang_es"; Description: "{cm:LangEs}"; Types: custom; Flags: fixed; ExtraDiskSpaceRequired: 63122309
Name: "lang_en"; Description: "{cm:LangEn}"; Types: custom; ExtraDiskSpaceRequired: 113895201
Name: "lang_fr"; Description: "{cm:LangFr}"; ExtraDiskSpaceRequired: 126934586
Name: "lang_de"; Description: "{cm:LangDe}"; ExtraDiskSpaceRequired: 188718384
Name: "lang_pt"; Description: "{cm:LangPt}"; ExtraDiskSpaceRequired: 118776515
Name: "lang_it"; Description: "{cm:LangIt}"; ExtraDiskSpaceRequired: 120880814

[Tasks]
Name: "autostart"; Description: "{cm:TaskAutostart}"
Name: "desktopicon"; Description: "{cm:TaskDesktop}"
; Kokoro (docs\adr\0020-voz-kokoro-sin-tarjeta.md): solo si el equipo tiene AVX2
; y 8 GB; setup.ps1 mide y decide. Piper se instala siempre.
Name: "kokoro"; Description: "{cm:TaskKokoro}"; GroupDescription: "{cm:GroupKokoro}"; Check: PuedeKokoro
; La traduccion (docs\adr\0016-traduccion-local.md). La alta viene marcada solo si
; el equipo puede usarla (12 GB de RAM y AVX2); si no, aparece desmarcada y con la
; razon. El 7B se ofrece con una tarjeta NVIDIA de 8 GB o mas. Medir, desmarcado.
Name: "transbasic"; Description: "{cm:TaskTransBasic}"; GroupDescription: "{cm:GroupTranslation}"
Name: "transhigh"; Description: "{cm:TaskTransHigh}"; GroupDescription: "{cm:GroupTranslation}"; Check: PuedeAlta
Name: "transhighno"; Description: "{code:DescripcionAltaNo}"; GroupDescription: "{cm:GroupTranslation}"; Flags: unchecked; Check: not PuedeAlta
Name: "trans7b"; Description: "{cm:TaskTrans7B}"; GroupDescription: "{cm:GroupTranslation}"; Flags: unchecked; Check: Puede7B
Name: "measure"; Description: "{cm:TaskMeasure}"; GroupDescription: "{cm:GroupTranslation}"; Flags: unchecked
; El diccionario del panel (docs\adr\0017-diccionario-en-el-panel.md), marcado.
Name: "dictionary"; Description: "{cm:TaskDictionary}"; GroupDescription: "{cm:GroupDictionary}"

[Files]
Source: "..\read_aloud.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\read_aloud_daemon.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\stop_read_aloud.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\setup.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\install_startup.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\iniciar_read_aloud.vbs"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\cerrar_read_aloud.vbs"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\abrir_ajustes_read_aloud.vbs"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\iconos\yomika-voice.ico"; DestDir: "{app}\iconos"; Flags: ignoreversion
Source: "..\parar_read_aloud.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\quitar_descargas.ps1"; DestDir: "{app}"; Flags: ignoreversion
; El mismo, extraible antes de copiar nada: al actualizar desde una version que aun no
; lo tenia, hay que cerrar los procesos de Piper antes de reemplazar archivos.
Source: "..\parar_read_aloud.ps1"; DestDir: "{tmp}"; Flags: dontcopy
Source: "..\VERSION"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\NOTICE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.es.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\CHANGELOG.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\lib\*"; DestDir: "{app}\lib"; Excludes: "__pycache__"; Flags: ignoreversion recursesubdirs
Source: "..\config\*"; DestDir: "{app}\config"; Excludes: "*.local.psd1,settings.psd1"; Flags: ignoreversion recursesubdirs
; settings.psd1 se edita a mano (esta documentado): solo se instala si no existe, para no
; borrar lo que la persona haya cambiado al actualizar.
Source: "..\config\settings.psd1"; DestDir: "{app}\config"; Flags: onlyifdoesntexist uninsneveruninstall
Source: "..\docs\*.md"; DestDir: "{app}\docs"; Flags: ignoreversion

; Los accesos con el nombre anterior (hasta la 1.11): si no, quedarian los dos.
[InstallDelete]
Type: files; Name: "{autoprograms}\Read Aloud.lnk"
Type: files; Name: "{autoprograms}\Ajustes de Read Aloud.lnk"
Type: files; Name: "{autoprograms}\Read Aloud settings.lnk"
Type: files; Name: "{autoprograms}\Cerrar Read Aloud.lnk"
Type: files; Name: "{autoprograms}\Close Read Aloud.lnk"
Type: files; Name: "{autoprograms}\Desinstalar Read Aloud.lnk"
Type: files; Name: "{autoprograms}\Uninstall Read Aloud.lnk"
Type: files; Name: "{autodesktop}\Read Aloud.lnk"
Type: files; Name: "{userstartup}\Read Aloud.lnk"
Type: files; Name: "{app}\crear_icono.ps1"
Type: files; Name: "{app}\read_aloud_piper\read_aloud.ico"

[Icons]
Name: "{autoprograms}\Yomika-Voice"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\iniciar_read_aloud.vbs"""; WorkingDir: "{app}"; IconFilename: "{app}\iconos\yomika-voice.ico"
Name: "{autoprograms}\{cm:IconSettings}"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\abrir_ajustes_read_aloud.vbs"""; WorkingDir: "{app}"; IconFilename: "{app}\iconos\yomika-voice.ico"
Name: "{autodesktop}\Yomika-Voice"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\abrir_ajustes_read_aloud.vbs"""; WorkingDir: "{app}"; IconFilename: "{app}\iconos\yomika-voice.ico"; Tasks: desktopicon
Name: "{autoprograms}\{cm:IconClose}"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\cerrar_read_aloud.vbs"""; WorkingDir: "{app}"
Name: "{autoprograms}\{cm:IconVoices}"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\setup.ps1"" -NoStartupPrompt"; WorkingDir: "{app}"
Name: "{autoprograms}\{cm:IconUninstall}"; Filename: "{uninstallexe}"
Name: "{userstartup}\Yomika-Voice"; Filename: "{sys}\wscript.exe"; Parameters: """{app}\iniciar_read_aloud.vbs"""; WorkingDir: "{app}"; Tasks: autostart

[Run]
Filename: "{sys}\wscript.exe"; Parameters: """{app}\iniciar_read_aloud.vbs"""; WorkingDir: "{app}"; Description: "{cm:RunNow}"; Flags: postinstall nowait skipifsilent
; Actualizar solo (1.5.4): Yomika-Voice corre este instalador sin ventanas
; (/VERYSILENT /AUTOACTUALIZAR=1) y el instalador lo cierra antes de copiar.
; La casilla de arriba es solo del asistente: en silencio, lo vuelve a abrir
; CurStepChanged, despues de setup.ps1 (1.5.5). Aqui no: [Run] corre antes de
; ssPostInstall, y el lector arrancaba sin lo que setup.ps1 aun no instalaba.

[UninstallRun]
Filename: "{sys}\wscript.exe"; Parameters: """{app}\cerrar_read_aloud.vbs"""; RunOnceId: "CerrarReadAloud"; Flags: runhidden waituntilterminated
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\parar_read_aloud.ps1"" -Root ""{app}"""; RunOnceId: "PararReadAloud"; Flags: runhidden waituntilterminated
; Lo que bajo setup.ps1 se quita aqui, mientras estan los catalogos de config\ que
; dicen que es suyo: lo que alguien agrego a mano en esas carpetas se queda.
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\quitar_descargas.ps1"""; RunOnceId: "QuitarDescargas"; Flags: runhidden waituntilterminated

[Code]
// Lo que el equipo puede usar para la traduccion: RAM, AVX2 y la memoria de la
// tarjeta NVIDIA (nvidia-smi). Se mira una vez al empezar.
type
  TMemoryStatusEx = record
    dwLength: DWORD;
    dwMemoryLoad: DWORD;
    ullTotalPhys: Int64;
    ullAvailPhys: Int64;
    ullTotalPageFile: Int64;
    ullAvailPageFile: Int64;
    ullTotalVirtual: Int64;
    ullAvailVirtual: Int64;
    ullAvailExtendedVirtual: Int64;
  end;

function GlobalMemoryStatusEx(var Estado: TMemoryStatusEx): BOOL;
  external 'GlobalMemoryStatusEx@kernel32.dll stdcall';
function IsProcessorFeaturePresent(Funcion: DWORD): BOOL;
  external 'IsProcessorFeaturePresent@kernel32.dll stdcall';
function GetTickCount: DWORD;
  external 'GetTickCount@kernel32.dll stdcall';

var
  RamMB: Integer;
  TieneAvx2: Boolean;
  VramMB: Integer;
  CodigoDeSetup: Integer;

function LeerVramNvidia: Integer;
var
  Archivo: String;
  Texto: AnsiString;
  Codigo: Integer;
begin
  Result := 0;
  Archivo := ExpandConstant('{tmp}\vram.txt');
  if Exec(ExpandConstant('{cmd}'), '/c nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits > "' + Archivo + '" 2>nul',
    '', SW_HIDE, ewWaitUntilTerminated, Codigo) and (Codigo = 0) then
    if LoadStringFromFile(Archivo, Texto) then
      Result := StrToIntDef(Trim(String(Texto)), 0);
end;

function InitializeSetup: Boolean;
var
  Estado: TMemoryStatusEx;
begin
  Estado.dwLength := SizeOf(Estado);
  RamMB := 0;
  if GlobalMemoryStatusEx(Estado) then
    RamMB := Estado.ullTotalPhys div (1024 * 1024);
  // 40 = PF_AVX2_INSTRUCTIONS_AVAILABLE
  TieneAvx2 := IsProcessorFeaturePresent(40);
  VramMB := LeerVramNvidia;
  Result := True;
end;

// 12 GB de RAM: un equipo de 12 GB informa algo menos (la memoria reservada).
function PuedeAlta: Boolean;
begin
  Result := (RamMB >= 11 * 1024) and TieneAvx2;
end;

// 8 GB de RAM: Kokoro ocupa 0,8.
function PuedeKokoro: Boolean;
begin
  Result := (RamMB >= 7 * 1024) and TieneAvx2;
end;

function Puede7B: Boolean;
begin
  Result := PuedeAlta and (VramMB >= 7500);
end;

function DescripcionAltaNo(Param: String): String;
var
  Razon: String;
begin
  if not TieneAvx2 then
    Razon := CustomMessage('NoHighAvx2')
  else
    Razon := FmtMessage(CustomMessage('NoHighRam'), [IntToStr((RamMB + 512) div 1024)]);
  Result := FmtMessage(CustomMessage('TaskTransHighNo'), [Razon]);
end;

function ArgumentosTraduccion: String;
var
  Alta: Boolean;
begin
  Alta := WizardIsTaskSelected('transhigh') or WizardIsTaskSelected('transhighno');
  Result := '';
  if not WizardIsTaskSelected('transbasic') and not Alta and not WizardIsTaskSelected('trans7b') then
    Result := ' -SkipTranslation';
  if Alta then Result := Result + ' -TranslationHigh';
  if WizardIsTaskSelected('trans7b') then Result := Result + ' -Translation7B';
end;

// La actualizacion que hace Yomika-Voice solo (/AUTOACTUALIZAR=1, 1.5.4): al
// terminar se vuelve a abrir Yomika-Voice aunque el instalador corra en silencio.
function EsActualizacionAutomatica: Boolean;
begin
  Result := ExpandConstant('{param:AUTOACTUALIZAR|0}') = '1';
end;

function ArgumentosKokoro: String;
begin
  Result := '';
  if WizardIsTaskSelected('kokoro') then Result := ' -Kokoro';
end;

function ArgumentosDiccionario: String;
begin
  Result := '';
  if not WizardIsTaskSelected('dictionary') then Result := ' -SkipDictionary';
end;

// En la actualizacion que Yomika-Voice hace solo nadie ve las casillas: mandan
// las piezas que la persona dejo en Ajustes, "Descargas y reparacion", que
// estan en opciones_instalacion.txt (setup.ps1 lo lee si no recibe opciones).
// Con las casillas de la primera vez se volveria a bajar lo que quito.
function ConOpcionesGuardadas: Boolean;
begin
  Result := EsActualizacionAutomatica and
    FileExists(ExpandConstant('{app}\read_aloud_piper\runtime\opciones_instalacion.txt'));
end;

function ArgumentosDePiezas: String;
begin
  Result := '';
  if not ConOpcionesGuardadas then Result := ArgumentosTraduccion + ArgumentosDiccionario + ArgumentosKokoro;
end;

// Si en Carpeta no hay una instalacion con ajustes o voces.
function InstalacionNueva(const Carpeta: String): Boolean;
begin
  Result := not FileExists(Carpeta + '\read_aloud_piper\runtime\ajustes.json') and
    not DirExists(Carpeta + '\read_aloud_piper\voices');
end;

// Al actualizar, los idiomas ya se cambian en Ajustes: no se preguntan, para no
// deshacer lo que se agrego o se quito alli.
function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := (PageID = wpSelectComponents) and not InstalacionNueva(WizardDirValue);
end;

// Solo en una instalacion nueva: los idiomas marcados (si no son el español y el
// inglés de siempre) y el idioma del asistente.
function ArgumentosIdiomas: String;
var
  Lista: String;
begin
  Result := '';
  if not InstalacionNueva(ExpandConstant('{app}')) then Exit;
  Lista := 'es';
  if WizardIsComponentSelected('lang_en') then Lista := Lista + ',en';
  if WizardIsComponentSelected('lang_fr') then Lista := Lista + ',fr';
  if WizardIsComponentSelected('lang_de') then Lista := Lista + ',de';
  if WizardIsComponentSelected('lang_pt') then Lista := Lista + ',pt';
  if WizardIsComponentSelected('lang_it') then Lista := Lista + ',it';
  if Lista <> 'es,en' then Result := ' -Languages ' + Lista;
  Result := Result + ' -UiLanguage ' + ActiveLanguage;
end;

// Las bibliotecas que necesita piper.exe (igual que Test-VcRuntime).
function HayVisualC: Boolean;
begin
  Result := FileExists(ExpandConstant('{sys}\vcruntime140.dll')) and
    FileExists(ExpandConstant('{sys}\vcruntime140_1.dll')) and
    FileExists(ExpandConstant('{sys}\msvcp140.dll'));
end;

function MismoContenido(const A, B: String): Boolean;
begin
  try
    Result := GetSHA256OfFile(A) = GetSHA256OfFile(B);
  except
    Result := False;
  end;
end;

// Guarda una copia de Origen en copia_de_config_anterior con un nombre libre
// (settings.psd1, settings-1.psd1...), sin tocar las que ya haya. Copia: la
// ruta que hizo; vacia si no hacia falta (no hay Origen o, con Repetida False,
// ya hay una copia igual). Devuelve False si no se pudo.
function GuardarCopia(const Origen: String; const Repetida: Boolean; var Copia: String): Boolean;
var
  Carpeta, Nombre, Extension, Destino: String;
  I: Integer;
begin
  Copia := '';
  Result := True;
  if not FileExists(Origen) then Exit;
  Carpeta := ExpandConstant('{app}\copia_de_config_anterior');
  Extension := ExtractFileExt(Origen);
  Nombre := ChangeFileExt(ExtractFileName(Origen), '');
  Result := False;
  if not ForceDirectories(Carpeta) then Exit;
  for I := 0 to 999 do
  begin
    Destino := Carpeta + '\' + Nombre;
    if I > 0 then Destino := Destino + '-' + IntToStr(I);
    Destino := Destino + Extension;
    if FileExists(Destino) then
    begin
      if not Repetida and MismoContenido(Origen, Destino) then
      begin
        Result := True;
        Exit;
      end;
    end
    else if not DirExists(Destino) then
    begin
      if FileCopy(Origen, Destino, True) then
      begin
        Result := MismoContenido(Origen, Destino);
        if Result then Copia := Destino else DeleteFile(Destino);
        Exit;
      end;
      // Si no la creo otro proceso justo ahora, es que no se puede escribir.
      if not FileExists(Destino) then Exit;
    end;
  end;
end;

// Al actualizar, el proceso residente tiene los archivos en uso: se cierra antes.
// Y los diccionarios de fabrica se reemplazan por los nuevos: se guarda una copia
// de los actuales por si la persona los habia editado a mano (lo suyo, sus
// ajustes y su diccionario, vive en read_aloud_piper\runtime y no se toca).
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Codigo: Integer;
  Copia: String;
  Nombre: String;
  I: Integer;
begin
  // Sin ventanas, el permiso de administrador para Visual C++ sale donde nadie
  // lo ve y caduca a los dos minutos. Se dice antes de cerrar el lector y de
  // copiar nada: lo que hubiera instalado sigue como estaba (codigo 7).
  if WizardSilent and not HayVisualC then
  begin
    Result := CustomMessage('SilentNoVc');
    Exit;
  end;
  // La copia, antes de cerrar el lector: si falla, no se cambio nada.
  for I := 0 to 1 do
  begin
    if I = 0 then Nombre := 'terms_es.tsv' else Nombre := 'terms_en.tsv';
    if not GuardarCopia(ExpandConstant('{app}\config\') + Nombre, False, Copia) then
    begin
      Result := FmtMessage(CustomMessage('BackupFailedSetup'), [Nombre]);
      Exit;
    end;
  end;
  if FileExists(ExpandConstant('{app}\cerrar_read_aloud.vbs')) then
  begin
    Exec(ExpandConstant('{sys}\wscript.exe'), '"' + ExpandConstant('{app}\cerrar_read_aloud.vbs') + '"', '', SW_HIDE, ewWaitUntilTerminated, Codigo);
    Sleep(2500);
  end;

  // Lo que siga vivo (el proceso residente que no alcanzo a cerrarse, los
  // piper.exe que dejo huerfanos) tiene archivos abiertos y Windows no deja
  // sobrescribirlos. Solo se cierran los de esta carpeta.
  if DirExists(ExpandConstant('{app}')) then
  begin
    ExtractTemporaryFile('parar_read_aloud.ps1');
    Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
      '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{tmp}\parar_read_aloud.ps1') + '" -Root "' + ExpandConstant('{app}') + '"',
      '', SW_HIDE, ewWaitUntilTerminated, Codigo);
  end;

  Result := '';
end;

// ---------------------------------------------------------------------------
// La pagina de avance. setup.ps1 corre sin consola (una consola a la vista
// confundia: no se sabia si habia que hacer algo) y escribe su avance en un
// archivo (lib\ReadAloud.Setup.ps1): el codigo del paso, lo bajado y el total.
// Esta pagina lo lee cada cuarto de segundo y lo muestra con el tiempo que
// lleva cada paso, para que nada parezca trabado. El codigo de salida lo deja
// cmd.exe en otro archivo al terminar, aunque PowerShell se cierre sin llegar
// a escribir el avance.
// ---------------------------------------------------------------------------

// El valor de "clave=valor" en las lineas del archivo de avance.
function ValorDe(const Lineas: TArrayOfString; const Clave: String): String;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to GetArrayLength(Lineas) - 1 do
    if Pos(Clave + '=', Lineas[I]) = 1 then
    begin
      Result := Copy(Lineas[I], Length(Clave) + 2, MaxInt);
      Exit;
    end;
end;

function FormatoTiempo(Ms: DWORD): String;
var
  S: Integer;
  Segundos: String;
begin
  S := Ms div 1000;
  if S < 60 then
    Result := FmtMessage(CustomMessage('TimeSeconds'), [IntToStr(S)])
  else
  begin
    Segundos := IntToStr(S mod 60);
    if Length(Segundos) < 2 then Segundos := '0' + Segundos;
    Result := FmtMessage(CustomMessage('TimeMinutes'), [IntToStr(S div 60), Segundos]);
  end;
end;

// El texto de un paso; un codigo que esta version no conoce se muestra tal cual.
function TextoPaso(const Codigo: String): String;
begin
  try
    Result := CustomMessage('Step_' + Codigo);
  except
    Result := Codigo;
  end;
end;

// Los MB con la coma de los decimales en espanol.
function TextoMB(const Valor: String): String;
begin
  Result := Valor;
  if ActiveLanguage = 'es' then StringChangeEx(Result, '.', ',', True);
end;

// Corre powershell.exe con estos parametros, oculto, y muestra el avance de
// ArchivoAvance hasta que termina (si el archivo no existe, TextoFijo). Devuelve
// False si no se pudo arrancar. Codigo: el de salida (-1 si no se supo). Motivo:
// lo que dejo setup.ps1 en "error=".
function EjecutarConAvance(const Parametros, ArchivoAvance, TextoFijo: String; var Codigo: Integer; var Motivo: String): Boolean;
var
  Pagina: TOutputProgressWizardPage;
  Tiempo: TNewStaticText;
  Marquesina: TNewProgressBar;
  ArchivoCodigo, Paso, PasoAnterior, Texto, Detalle: String;
  Lineas: TArrayOfString;
  Contenido: AnsiString;
  Inicio, InicioPaso: DWORD;
  BajadoKB, TotalKB, Nada, Intento: Integer;
begin
  Codigo := -1;
  Motivo := '';
  ArchivoCodigo := ArchivoAvance + '.codigo';
  DeleteFile(ArchivoAvance);
  DeleteFile(ArchivoCodigo);
  // cmd /c quita las comillas de fuera. "call echo %^ERRORLEVEL%" lee el codigo
  // despues de que PowerShell termina (sin call, cmd lo leeria antes de empezar).
  Result := Exec(ExpandConstant('{cmd}'),
    '/c ""' + ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe') + '" ' + Parametros +
    ' & call echo %^ERRORLEVEL%>"' + ArchivoCodigo + '""',
    ExpandConstant('{app}'), SW_HIDE, ewNoWait, Nada);
  if not Result then Exit;

  Pagina := CreateOutputProgressPage(CustomMessage('ProgressTitle'), CustomMessage('ProgressSubtitle'));
  // Una barra que se mueve sola para los pasos que no son descargas.
  Marquesina := TNewProgressBar.Create(Pagina);
  Marquesina.Parent := Pagina.Surface;
  Marquesina.Left := Pagina.ProgressBar.Left;
  Marquesina.Top := Pagina.ProgressBar.Top;
  Marquesina.Width := Pagina.ProgressBar.Width;
  Marquesina.Height := Pagina.ProgressBar.Height;
  Marquesina.Style := npbstMarquee;
  Tiempo := TNewStaticText.Create(Pagina);
  Tiempo.Parent := Pagina.Surface;
  Tiempo.Left := 0;
  Tiempo.Top := Pagina.ProgressBar.Top + Pagina.ProgressBar.Height + ScaleY(12);
  Tiempo.Caption := '';
  Pagina.SetText(TextoFijo, '');
  Pagina.SetProgress(0, 0);
  Pagina.Show;
  try
    Inicio := GetTickCount;
    InicioPaso := Inicio;
    PasoAnterior := '';
    // Si setup.ps1 esta escribiendo el avance justo al leerlo, se deja en
    // pantalla lo ultimo que se leyo.
    Texto := TextoFijo;
    Detalle := '';
    BajadoKB := 0;
    TotalKB := 0;
    while not FileExists(ArchivoCodigo) do
    begin
      if LoadStringsFromFile(ArchivoAvance, Lineas) then
      begin
        Texto := TextoFijo;
        Paso := ValorDe(Lineas, 'paso');
        if Paso <> PasoAnterior then
        begin
          PasoAnterior := Paso;
          InicioPaso := GetTickCount;
        end;
        if (Paso <> '') and (Paso <> 'inicio') then
          Texto := FmtMessage(CustomMessage('StepOf'), [ValorDe(Lineas, 'numero'), ValorDe(Lineas, 'pasos'), TextoPaso(Paso)]);
        BajadoKB := StrToIntDef(ValorDe(Lineas, 'bajado_kb'), 0);
        TotalKB := StrToIntDef(ValorDe(Lineas, 'total_kb'), 0);
        Detalle := ValorDe(Lineas, 'detalle');
        if TotalKB > 0 then
          Detalle := Detalle + '   ' + FmtMessage(CustomMessage('Downloaded'), [TextoMB(ValorDe(Lineas, 'bajado_mb')), TextoMB(ValorDe(Lineas, 'total_mb'))]);
      end;
      Pagina.Msg1Label.Caption := Texto;
      Pagina.Msg2Label.Caption := Detalle;
      Tiempo.Caption := FmtMessage(CustomMessage('Elapsed'), [FormatoTiempo(GetTickCount - InicioPaso), FormatoTiempo(GetTickCount - Inicio)]);
      // SetProgress tambien atiende la ventana (se puede mover, no se "congela").
      Marquesina.Visible := TotalKB <= 0;
      if TotalKB > 0 then
        Pagina.SetProgress(BajadoKB, TotalKB)
      else
        Pagina.SetProgress(0, 0);
      Sleep(250);
    end;
    // cmd escribe el codigo al terminar; se espera un momento por si aun no lo cerro.
    for Intento := 1 to 20 do
    begin
      if LoadStringFromFile(ArchivoCodigo, Contenido) and (Trim(String(Contenido)) <> '') then
      begin
        Codigo := StrToIntDef(Trim(String(Contenido)), -1);
        Break;
      end;
      Sleep(100);
    end;
    if LoadStringsFromFile(ArchivoAvance, Lineas) then
      Motivo := ValorDe(Lineas, 'error');
  finally
    Pagina.Hide;
  end;
end;

// El aviso de un fallo, con el motivo si setup.ps1 lo dejo.
function ConMotivo(const Aviso, Motivo: String): String;
begin
  Result := Aviso;
  if Motivo <> '' then
    Result := Result + #13#10#13#10 + FmtMessage(CustomMessage('FailReason'), [Motivo]);
end;

// BEGIN aviso de la prueba
// La causa de la prueba fallida, en el idioma del asistente, con lo que
// setup.ps1 dejo en el archivo de avance (lib\ReadAloud.Setup.ps1).
function CausaDeLaPrueba(const Lineas: TArrayOfString): String;
var
  Causa, Detalle: String;
begin
  Causa := ValorDe(Lineas, 'error_causa');
  if (Causa = 'no_piper') or (Causa = 'no_voz') or (Causa = 'no_arranca') or
     (Causa = 'se_cerro') or (Causa = 'sin_audio') or (Causa = 'tiempo') then
    Result := FmtMessage(CustomMessage('Cause_' + Causa), [ValorDe(Lineas, 'error_salida')])
  else
    Result := CustomMessage('Cause_otro');
  Detalle := ValorDe(Lineas, 'error_detalle');
  if Detalle <> '' then
    Result := Result + #13#10 + FmtMessage(CustomMessage('CauseDetail'), [Detalle]);
  if ValorDe(Lineas, 'error_vc') = 'falta' then
    Result := Result + #13#10#13#10 + CustomMessage('CauseVc');
end;

// El aviso cuando setup.ps1 sale con error: si lo que fallo es la prueba de la
// voz, dice eso, la voz y la causa; si no (la descarga, el disco...), el aviso
// de siempre con el motivo.
function AvisoDeVoces(const ArchivoAvance, Motivo: String): String;
var
  Lineas: TArrayOfString;
begin
  if LoadStringsFromFile(ArchivoAvance, Lineas) and (ValorDe(Lineas, 'error_tipo') = 'prueba') then
    Result := FmtMessage(CustomMessage('VoiceTestFailed'), [ValorDe(Lineas, 'error_voz'), CausaDeLaPrueba(Lineas)])
  else
    Result := ConMotivo(CustomMessage('VoicesFailed'), Motivo);
end;
// END aviso de la prueba

// Despues de copiar los archivos se baja el motor de voz y las voces. Si falla,
// la instalacion no se da por buena en silencio: se avisa y se dice como seguir.
procedure CurStepChanged(CurStep: TSetupStep);
var
  Codigo: Integer;
  Ok: Boolean;
  Motivo, Runtime, Idiomas: String;
begin
  if CurStep = ssPostInstall then
  begin
    // Antes de crear nada en la carpeta de datos: decide si es nueva.
    Idiomas := ArgumentosIdiomas;
    // Lo elegido en el asistente queda guardado: setup.ps1 lo usa cuando lo
    // abren sin opciones ("Instalar o reparar las voces" o el aviso del
    // lector cuando faltan las voces), para no instalar lo que se desmarco ni
    // dejar sin reparar lo que se marco.
    Runtime := ExpandConstant('{app}\read_aloud_piper\runtime');
    ForceDirectories(Runtime);
    if not ConOpcionesGuardadas then
      SaveStringToFile(Runtime + '\opciones_instalacion.txt', Trim(ArgumentosDePiezas), False);
    WizardForm.StatusLabel.Caption := CustomMessage('StatusVoices');
    // Sin la pausa al fallar: sin consola no hay donde pulsar Enter. El motivo
    // de un fallo llega por el archivo de avance y se dice en el aviso.
    Ok := EjecutarConAvance('-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\setup.ps1') + '" -NoStartupPrompt' +
      ' -ProgressFile "' + Runtime + '\progreso_instalacion.txt"' + ArgumentosDePiezas + Idiomas,
      Runtime + '\progreso_instalacion.txt', CustomMessage('ProgressStarting'), Codigo, Motivo);
    if Ok then CodigoDeSetup := Codigo else CodigoDeSetup := 1;
    // 2: las voces estan, pero alguna parte de la traduccion o del diccionario no.
    if Ok and (Codigo = 2) then
      SuppressibleMsgBox(ConMotivo(CustomMessage('TranslationFailed'), Motivo), mbInformation, MB_OK, IDOK)
    else if (not Ok) or (Codigo <> 0) then
      SuppressibleMsgBox(AvisoDeVoces(Runtime + '\progreso_instalacion.txt', Motivo), mbError, MB_OK, IDOK);

    // Medir este equipo: el proceso residente arranca oculto y mide en segundo
    // plano; el resultado lo usa la traduccion Automatica. Con la misma pagina,
    // para que no parezca trabado.
    if Ok and (Codigo <> 1) and WizardIsTaskSelected('measure') then
      EjecutarConAvance('-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\read_aloud.ps1') + '" -MeasureDevice',
        Runtime + '\progreso_medir.txt', CustomMessage('StepMeasure'), Codigo, Motivo);

    // Actualizar solo: Yomika-Voice se vuelve a abrir al final, con todo lo que
    // setup.ps1 instalo ya en su sitio.
    if EsActualizacionAutomatica then
      Exec(ExpandConstant('{sys}\wscript.exe'), '"' + ExpandConstant('{app}\iniciar_read_aloud.vbs') + '"',
        ExpandConstant('{app}'), SW_HIDE, ewNoWait, Codigo);
  end;
end;

// Si setup.ps1 no termino bien, el instalador no sale con 0: en silencio no se
// ve ningun aviso. 101: sin voz que lea; 102: falta algo de la traduccion, del
// diccionario o de Kokoro.
function GetCustomSetupExitCode: Integer;
begin
  Result := 0;
  if CodigoDeSetup = 2 then Result := 102
  else if CodigoDeSetup <> 0 then Result := 101;
end;

// ---------------------------------------------------------------------------
// Al desinstalar, los datos de la persona se quedan salvo que responda No.
// En silencio nadie responde: se quedan.
// ---------------------------------------------------------------------------
var
  CopiaAjustes: String;

// Carpeta (dentro de la instalacion) es un enlace a otro sitio.
function EsEnlace(const Carpeta: String): Boolean;
var
  Datos: TFindRec;
begin
  Result := False;
  if FindFirst(ExpandConstant('{app}\') + Carpeta, Datos) then
  begin
    // $400 = FILE_ATTRIBUTE_REPARSE_POINT
    Result := (Datos.Attributes and $400) <> 0;
    FindClose(Datos);
  end;
end;

// Borra una carpeta de la instalacion y dice si ya no esta. DelTree quita un
// enlace sin entrar en el, pero seguiria por uno que este mas arriba: con
// read_aloud_piper enlazada a otro disco, no se borra nada de alla.
function Borrar(const Carpeta: String): Boolean;
begin
  Result := False;
  if (Pos('read_aloud_piper\', Carpeta) = 1) and EsEnlace('read_aloud_piper') then Exit;
  Result := DelTree(ExpandConstant('{app}\') + Carpeta, True, True, True);
  if not Result and DirExists(ExpandConstant('{app}\') + Carpeta) then
  begin
    Sleep(1500);
    Result := DelTree(ExpandConstant('{app}\') + Carpeta, True, True, True);
  end;
end;

// Las versiones hasta la 1.11.0-rc.12 anotaron settings.psd1 entre lo que borra
// el desinstalador, y esa nota sigue en su registro: se guarda una copia antes.
// Corre ya confirmada la desinstalacion y antes de borrar nada: cancelar no
// deja copias, y si una falla no se desinstala.
procedure GuardarAntesDeBorrar;
var
  I: Integer;
  Nombre, Copia: String;
begin
  for I := 0 to 2 do
  begin
    case I of
      0: Nombre := 'settings.psd1';
      1: Nombre := 'terms_es.tsv';
    else
      Nombre := 'terms_en.tsv';
    end;
    if not GuardarCopia(ExpandConstant('{app}\config\') + Nombre, I = 0, Copia) then
    begin
      if CopiaAjustes <> '' then DeleteFile(CopiaAjustes);
      SuppressibleMsgBox(FmtMessage(CustomMessage('BackupFailed'), [Nombre]), mbError, MB_OK, IDOK);
      Abort;
    end;
    if I = 0 then CopiaAjustes := Copia;
  end;
end;

// Devuelve settings.psd1 a su sitio. La copia solo se borra si lo que quedo es
// igual; si no, se quedan los dos.
procedure DevolverAjustes;
var
  Destino: String;
begin
  if CopiaAjustes = '' then Exit;
  Destino := ExpandConstant('{app}\config\settings.psd1');
  if not FileExists(Destino) and ForceDirectories(ExpandConstant('{app}\config')) then
    FileCopy(CopiaAjustes, Destino, True);
  if MismoContenido(CopiaAjustes, Destino) then
    DeleteFile(CopiaAjustes)
  else
    SuppressibleMsgBox(FmtMessage(CustomMessage('SettingsRecovery'), [CopiaAjustes]), mbError, MB_OK, IDOK);
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Conservar: Boolean;
begin
  if CurUninstallStep = usUninstall then GuardarAntesDeBorrar;
  if CurUninstallStep = usPostUninstall then
  begin
    // Lo primero: si algo de abajo falla, los ajustes ya estan en su sitio.
    DevolverAjustes;
    // Solo un No explicito autoriza a borrar datos.
    Conservar := True;
    if not UninstallSilent then
      Conservar := MsgBox(CustomMessage('KeepData'), mbConfirmation, MB_YESNO or MB_DEFBUTTON1) <> IDNO;
    // Para saber por /LOG que desinstalador corrio: los anteriores no lo dicen.
    if Conservar then Log('Yomika-Voice: se conservan los datos') else Log('Yomika-Voice: la persona pidio borrar los datos');
    // El motor y los temporales son siempre de Yomika-Voice. Las voces, los
    // traductores y los diccionarios que bajo ya los quito quitar_descargas.ps1.
    // La clave y la carpeta de translateLocally son compartidas con el programa
    // del mismo nombre: no se tocan.
    Borrar('read_aloud_piper\bin');
    Borrar('read_aloud_piper\tmp');
    // Los archivos de la pagina de avance de la instalacion.
    DeleteFile(ExpandConstant('{app}\read_aloud_piper\runtime\progreso_instalacion.txt'));
    DeleteFile(ExpandConstant('{app}\read_aloud_piper\runtime\progreso_instalacion.txt.codigo'));
    DeleteFile(ExpandConstant('{app}\read_aloud_piper\runtime\progreso_medir.txt.codigo'));
    if not Conservar then
    begin
      Borrar('copia_de_config_anterior');
      Borrar('read_aloud_piper');
      Borrar('config');
    end;
    // Solo si quedo vacia.
    RemoveDir(ExpandConstant('{app}'));
    if FileExists(ExpandConstant('{app}\read_aloud_piper\bin\piper\piper.exe')) or
       FileExists(ExpandConstant('{app}\read_aloud_piper\traduccion\llama\llama-server.exe')) or
       FileExists(ExpandConstant('{app}\read_aloud_piper\traduccion\translateLocally\translateLocally.exe')) then
      SuppressibleMsgBox(CustomMessage('LockedLeft'), mbInformation, MB_OK, IDOK);
  end;
end;
