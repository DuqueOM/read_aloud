#
# Ajustes de Yomika-Voice.
# Cambia lo que quieras aqui y reinicia el proceso residente: se cierra asi y
# la proxima lectura lo arranca con los ajustes nuevos (docs\configuracion.md).
#   . .\lib\ReadAloud.Core.ps1
#   Send-ReadAloudCommand -PipeName 'read_aloud_pipe' -Command @{ cmd = 'quit' }
#
# Si borras este archivo, el programa sigue funcionando con estos mismos
# valores por defecto.

@{
    # La voz de Piper de cada idioma: el nombre del modelo, sin la extension
    # .onnx. Debe existir en read_aloud_piper\voices. Mira las disponibles con
    # -ListVoices. Un idioma activo que no esta aqui usa la voz de
    # config\idiomas.psd1. Se siguen leyendo VoiceEs y VoiceEn, los nombres
    # de la 1.5: si estan en el mismo archivo, Voices manda.
    Voices = @{
        es = 'es_MX-claude-high'
        en = 'en_US-lessac-high'
    }

    # Los idiomas instalados y activos (docs\adr\0018-paquetes-de-idiomas.md):
    # los que se detectan al leer, se traducen y se buscan en el diccionario.
    # El espanol siempre. Se cambian en Ajustes, Idiomas (o con setup.ps1
    # -AddLanguage y -RemoveLanguage), que tambien baja lo que hace falta.
    Languages = @('es', 'en')
    # Leer con un solo flujo de audio, sin abrir un archivo por frase. Si el
    # dispositivo falla, sigue con el reproductor de archivos. $false usa
    # siempre el reproductor de archivos.
    ContinuousAudio = $true

    # Idioma principal: al que se traduce y en el que el diccionario da la
    # traduccion. 'auto' es el de la aplicacion (Language, abajo); puede ser
    # cualquier idioma activo. Segundo idioma: al que se traduce un texto que
    # ya esta en el principal; 'auto' es el ingles, o el espanol si el
    # principal es el ingles.
    MainLanguage = 'auto'
    SecondLanguage = 'auto'

    # Por idioma, se cambian en Ajustes: el motor de los que no son es ni en
    # ('piper' o 'qwen'), la voz de Qwen3-TTS elegida y el nombre puesto a
    # cada voz.
    Engines = @{}
    QwenVoices = @{}
    VoiceNames = @{}

    # Motor de cada idioma: 'auto', 'piper' o 'qwen'. Con 'auto' se lee con
    # la voz propia entrenada con Qwen3-TTS (docs\voz-personalizada.md) si
    # esta en QwenWorkDir y el equipo tiene una tarjeta NVIDIA de al menos
    # QwenMinVramGB; si no, con la voz de Piper de arriba. 'piper' fuerza
    # Piper. Si Qwen falla mientras lee, se sigue con Piper.
    EngineEs = 'auto'
    EngineEn = 'auto'
    # La voz que lee lo que no lee Qwen3-TTS, en espanol e ingles: 'auto'
    # (Kokoro si esta instalada y este equipo la genera en menos de la mitad
    # de lo que dura; si no, Piper), 'kokoro' o 'piper'. Piper lee siempre los
    # demas idiomas y lo que falle.
    BasicVoice = 'auto'
    # La carpeta de trabajo de la voz propia es de cada equipo: ponla en
    # config\settings.local.psd1, que no se versiona y manda sobre este
    # archivo. Vacia, no hay voz propia.
    QwenWorkDir = ''
    QwenMinVramGB = 7

    # Frases que se generan juntas con Qwen: mas es mas rapido en total, pero
    # cada grupo tarda mas en estar listo.
    QwenBatch = 4

    # Tope de caracteres por grupo: un grupo de frases largas tardaria en
    # estar listo y retrasaria a las que esperan detras. 0 = sin tope.
    QwenBatchChars = 320

    # En espanol e ingles, las frases seguidas de un parrafo se generan de
    # corrido, para que el tono no salte de una a otra (docs\adr\0021). Con
    # $false, cada frase por su lado, con los dos topes de arriba.
    QwenBlocks = $true

    # Qwen tarda unos 20 s en cargar, asi que se queda abierto (ocupa unos
    # 5 GB de la tarjeta grafica y 2.3 GB de RAM) y se cierra solo cuando otro
    # programa necesita la tarjeta. Con un numero mayor que 0, tambien se
    # cierra tras esos minutos sin leer, y entonces espera a la lectura
    # siguiente para volver a cargar.
    QwenIdleMinutes = 0

    # Si la lectura llega cuando Qwen aun esta cargando, espera hasta esos
    # segundos desde que arranco; pasados, lee con Piper hasta que Qwen
    # termine de cargar, en vez de dejar la lectura muda.
    QwenLoadWaitSeconds = 6

    # Si Qwen cedio la tarjeta, se vuelve a cargar en cuanto queden libres
    # QwenReopenFreeGB, para que la lectura siguiente no espere la carga.
    QwenReopen = $true
    QwenReopenFreeGB = 6

    # La RAM libre que hace falta para empezar a cargar Qwen (MB). Con menos se
    # lee con la voz basica y se carga sola cuando la haya. 0 = sin limite.
    QwenMinFreeRamMB = 2400

    # Cuanto del equipo puede usar Yomika-Voice: 'auto' (decide por el equipo y
    # respeta los ajustes de abajo), 'limited' (sin tarjeta grafica y con lo mas
    # ligero), 'balanced' (un solo modelo pesado en la tarjeta) o 'maximum' (lo
    # mejor instalado, aunque ocupe mas). Ver docs/configuracion.md.
    DeviceProfile = 'auto'

    # Cuanto audio se prepara por delante de lo que suena: 'auto' (todo, salvo
    # con bateria, en un equipo limitado o con poco disco), 'full' (todo),
    # 'balanced' (unos 15 minutos), 'limited' (unos 3) o 'demand' (unos 30
    # segundos). Ver docs/configuracion.md.
    ReadAhead = 'auto'

    # Rendimiento de la voz propia. 'rapido' la deja cargada: cada lectura
    # empieza en 1 o 2 s. 'ahorro' la carga con la primera lectura (unos 20 s)
    # y la libera tras SaverIdleMinutes sin leer. Tambien se cambia desde el
    # panel de ajustes del reproductor (la tuerca), que manda sobre esto.
    Performance = 'rapido'
    SaverIdleMinutes = 5

    # Velocidad. Mas alto es mas lento. 1.00 es la velocidad base del modelo.
    LengthScale = 1.06

    # Silencio en segundos despues de cada frase.
    SentenceSilence = 0.36

    # Variacion de la voz. Cambialos solo si quieres experimentar.
    NoiseScale = 0.667
    NoiseW = 0.8

    # Cada frase es un fragmento de audio, y es lo que se resalta en el panel
    # de texto. Las frases mas cortas que esto se juntan con la siguiente para
    # que no suenen entrecortadas.
    MinChunkChars = 25

    # Una frase mas larga que esto se parte donde se haria una pausa (; : una
    # coma, una raya). El primer fragmento de cada lectura usa FirstChunkChars,
    # el segundo uno y medio de eso, y el resto MaxChunkChars: asi la voz
    # empieza pronto y no hay un fragmento largo que retrase a los demas.
    # MaxChunkChars = 0 desactiva el partido.
    FirstChunkChars = 70
    MaxChunkChars = 180

    # Idioma que se usa cuando el texto es demasiado corto o ambiguo.
    FallbackLanguage = 'es'

    # Reproductor flotante.
    ShowPlayer = $true
    # Cerrar el reproductor al terminar una lectura, y al terminar una
    # traduccion (por defecto no: el panel queda a la vista para leerlo).
    PlayerAutoClose = $true
    PlayerAutoCloseTranslation = $false
    # Opacidad en reposo, de 0.3 a 1.0. Al hacer clic sobre el reproductor se
    # vuelve opaco del todo, y al hacer clic fuera regresa a este valor.
    PlayerOpacity = 0.75
    # Tema de color del reproductor y de los ajustes: 'system' (el de Windows),
    # 'dark' o 'light'. Acento: green, blue, purple, pink, orange, red, teal o
    # yellow. Se aplican al reiniciar el lector.
    # Idioma de la interfaz: 'auto' (el de Windows), 'es' o 'en'.
    Language = 'auto'

    # Avisar cuando haya una version nueva: una consulta a GitHub al dia (y al
    # abrir Yomika-Voice), que solo muestra un aviso en la bandeja; no instala nada
    # sin que lo confirmes. La consulta no incluye texto ni audio de lectura. $false lo apaga.
    UpdateCheck = $true
    # Actualizar solo: al abrir Yomika-Voice (y una vez al dia) busca una
    # version nueva; si la hay, la baja, comprueba su SHA-256 y la instala
    # cuando no suena nada (Yomika-Voice se cierra y vuelve a abrirse solo). En
    # una copia del repositorio (con .git), en vez del instalador hace git
    # pull de main (solo si esta en main y sin cambios) y se reinicia. Con
    # $false queda el aviso de arriba (UpdateCheck).
    UpdateAuto = $true
    Theme = 'system'
    Accent = 'purple'
    SkipSeconds = 10

    # Atajos de teclado globales. Formato: modificadores y tecla unidos con +,
    # por ejemplo 'Ctrl+Alt+V'. Modificadores: Ctrl, Alt, Shift, Win. Teclas:
    # letras, cifras, F1 a F24, Space, Enter, Left, Right, Up, Down, Home, End,
    # PageUp, PageDown, coma, punto, [ ], y las multimedia (MediaPlayPause,
    # MediaNext, MediaPrevious, MediaStop). Vacio ('') desactiva el atajo.
    # Ctrl+Shift+V se evita: muchos programas lo usan para pegar sin formato.
    # Todos son Ctrl+Alt, sin las teclas que con AltGr escriben algo en los
    # teclados en espanol (Q es la @ del latinoamericano): un atajo asi no se
    # activa, para no quitar ese caracter. R sube la velocidad (rapido) y L la
    # baja (lento).
    HotkeyRead = 'Ctrl+Alt+V'
    HotkeyStop = 'Ctrl+Alt+X'
    HotkeyToggle = 'Ctrl+Alt+P'
    HotkeyBack = 'Ctrl+Alt+,'
    HotkeyForward = 'Ctrl+Alt+.'
    HotkeyFaster = 'Ctrl+Alt+R'
    HotkeySlower = 'Ctrl+Alt+L'
    # Traduce lo seleccionado y lee la traduccion (docs\adr\0016).
    HotkeyTranslate = 'Ctrl+Alt+T'
    # Tamano de todo el reproductor (0.8 a 1.6) y de la letra del panel de
    # texto (10 a 22). Panel de texto al aparecer: 'recordar' (como lo
    # dejaste), 'abierto' o 'cerrado'.
    PlayerScale = 1.0
    TextFontSize = 13
    PanelOnShow = 'recordar'
    # Resalta en el panel, dentro de la frase que suena, la palabra que se
    # esta diciendo. Se estima por lo que dura el audio: puede ir una palabra
    # por delante o por detras.
    HighlightWord = $true
    # Leer tambien las tablas, los arboles y los diagramas de lo seleccionado.
    # Con $false se saltan, salvo que se seleccione solo la tabla.
    ReadTables = $false

    # Pausas, en segundos, que se agregan donde el texto cambia de bloque.
    # Van encima del silencio normal de fin de frase, asi que valores
    # pequenos ya se notan. Con 0 se desactiva cada una.
    PauseParagraph = 0.35      # entre un parrafo y el siguiente
    PauseBeforeHeading = 0.55  # antes de un titulo
    PauseAfterHeading = 0.30   # entre el titulo y lo que viene debajo
    PauseTableRow = 0.18       # entre filas de una tabla o vinetas de una lista

    # Horas que se conservan los WAV temporales antes de borrarlos.
    MaxTmpAgeHours = 6

    # Audio ya generado: cada frase se guarda estos minutos desde su ultimo
    # uso, para que releer el mismo texto, o una parte, no lo genere otra vez.
    # Va en read_aloud_piper\tmp\cache, con un tope de AudioCacheMB. Las
    # traducciones se guardan los mismos minutos, en memoria. 0 lo desactiva.
    AudioCacheMinutes = 10
    AudioCacheMB = 300

    # Traduccion rapida (docs\adr\0016-traduccion-local.md): traduce lo
    # seleccionado entre ingles y espanol, sin conexion, y lo lee con la voz
    # del otro idioma. Tambien se cambia desde el panel de ajustes.
    Translate = $true
    # Calidad: 'auto' (la mejor que el equipo puede usar), 'basic' (Bergamot)
    # o 'high' (un modelo de lenguaje).
    TranslateQuality = 'auto'

    # Cuando la traduccion de una parte no es segura. Si cambia una cifra, una
    # unidad o un nombre, o pierde una negacion o parte del texto, siempre se
    # vuelve al original. Con dudas menores: 'A2', se lee la traduccion con
    # aviso; 'A1', el original; 'B', pregunta.
    TranslateReview = 'A2'
    TranslateReviewSound = $false
    # Nombres que no se traducen, con sus mayusculas, y correcciones propias:
    # 'termino = traduccion', con la traduccion en el idioma principal (vale en
    # los dos sentidos). Quitar la linea deshace la correccion.
    # Ejemplo: @('Yomika-Voice', 'pull request = solicitud de cambios').
    # Hasta 32 de 100 caracteres.
    TranslateGlossary = @()
    # Prioridad de la tarjeta grafica, cuando la voz propia y el mejor
    # traductor no caben juntos: 'auto', 'voice' (la voz propia se queda) o
    # 'translation' (la voz propia cede la tarjeta y se lee con Piper).
    TranslatePriority = 'auto'
    # Volver sola a la voz propia tras estos minutos sin traducir, cuando
    # cedio la tarjeta. Nunca a mitad de una lectura.
    TranslateAutoReturn = $true
    TranslateReturnMinutes = 15
    # Modo subtitulos: lee el original con la voz de su idioma y muestra
    # debajo la traduccion, frase por frase, resaltada al mismo tiempo.
    # TranslatePractice es el nombre de la 1.4 (modo practica): se sigue
    # leyendo, y si esta en $true activa el modo subtitulos.
    TranslateSubtitles = $false
    TranslatePractice = $false
    # Que se marca, con el color de acento, en el texto pequeno (el original,
    # o la traduccion en el modo subtitulos) mientras suena su frase, para
    # distinguir los idiomas de un vistazo: 'always' (desde la 1.5.4: las
    # frases cortas enteras y, en las largas, la parte que va sonando), 'auto'
    # (solo en las frases largas y en los trozos que no se pudieron separar)
    # o 'never'.
    TranslateMarkOther = 'always'
    # Diccionario del panel (ADR 0017): Ctrl+clic en una palabra, o clic
    # derecho y "Buscar". Se usa si esta instalado (setup.ps1 lo instala
    # salvo con -SkipDictionary). El archivo para Anki: '' es
    # Documentos\Yomika-Voice\palabras_anki.csv.
    DictionaryPanel = $true
    DictionaryAnkiFile = ''
    # Al leer sin traducir, lo que sale arriba en la ventana de la palabra:
    # 'both' (la definicion y debajo la traduccion), 'definition' o
    # 'translation'. Con una traduccion en el panel salen siempre las dos.
    DictionaryShow = 'both'
    # Las palabras en espanol, con su definicion en espanol (Wikcionario). Con
    # $false, la de su traduccion al ingles, como antes de la 1.8.0.
    DictionaryOwnLanguage = $true
    # Seccion avanzada. El modelo: '' (automatico), 'hymt2-1.8b', 'hymt2-7b'
    # o 'translategemma-4b', si esta instalado. Donde corre: 'auto', 'gpu' o
    # 'cpu'.
    TranslateModel = ''
    TranslateDevice = 'auto'
    # Minutos sin traducir tras los que el traductor alto se cierra y deja la
    # memoria. Con la prioridad de traduccion se queda hasta volver a la voz.
    TranslateIdleMinutes = 10

    # Registro de eventos: una linea por lectura, frase, grupo de la voz,
    # espera y control que usas, en read_aloud_piper\runtime\eventos_AAAA-MM.jsonl
    # (uno por mes, solo en este equipo). Sirve para ver donde y por que hay
    # pausas y como rinde cada voz (docs\configuracion.md). De cada frase
    # guarda el largo, las palabras, las cifras y las siglas, no lo que dice;
    # con EventLogText = $true guarda tambien el texto. EventLogMonths: meses
    # que se conservan (0, todos). EventLog = $false lo apaga.
    EventLog = $true
    EventLogText = $false
    EventLogMonths = 12
}
