#
# Lo que hay para cada idioma y para cada par de idiomas: los paquetes de
# idiomas (docs\adr\0018-paquetes-de-idiomas.md), las voces de Piper que sabe
# instalar setup.ps1, los modelos de Bergamot de los idiomas nuevos y el
# diccionario del panel (docs\adr\0017-diccionario-en-el-panel.md). La
# traduccion entre espanol e ingles, y los modelos de lenguaje, siguen en
# config\traduccion.psd1.
#
# Cada idioma (Idiomas.<codigo ISO 639-1>) lleva:
#
#   Estado        'estable' (con las pruebas de calidad de es-en) o 'demo'
#                 (con las pruebas automaticas, sin oidos nativos; ADR 0018)
#   Orden         como se listan (en el asistente y en Ajustes)
#   Fijo          $true si siempre esta instalado (el espanol)
#   NombreIngles  el nombre en ingles, para pedirle una traduccion a Hy-MT2
#                 ("into French") y para translateLocally
#   Voz, VozRapida  la voz de Piper por defecto y la mas liviana, para un
#                 equipo lento (lib\ReadAloud.Voices.ps1); las dos en Voces
#
# Cada voz de Piper (Voces.<nombre>) lleva su Idioma, su Ruta en el
# repositorio de voces (sin la extension: se bajan el .onnx y el .onnx.json),
# Bytes y Sha256 del .onnx (los da la API de Hugging Face sin bajarlo),
# JsonSha256 del .onnx.json y la Licencia de su MODEL_CARD (con la Atribucion
# que pide, si pide una). Se bajan de Origenes.VocesPiper.
#
# Lo que tiene tildes o letras de otros alfabetos (el nombre del idioma en su
# idioma, sus palabras) va en config\idiomas\<codigo>.json, en UTF-8: este
# archivo y los .ps1 son ASCII (lib\ReadAloud.Languages.ps1 los junta).
#
# Las piezas del diccionario: setup.ps1 baja cada pieza de su origen, comprueba su sha256 y la deja en
# read_aloud_piper\diccionario\<Destino>. Nada de esto entra en el
# repositorio. Las piezas tienen el formato de config\traduccion.psd1, mas:
#
#   Formato     como se lee: 'wndb' (WordNet), 'stardict' o
#               'tsvdef' (definiciones en el idioma de la palabra)
#   Archivos    lo que tiene que traer la carpeta para que sirva
#   Excluir     archivos del zip que no se instalan
#   Licencia, Atribucion y Fuente: para la ventana, "Acerca de" y NOTICE
#
# Cada zip trae una sola carpeta, que queda con el nombre de Destino.
#
# Url puede empezar con el nombre de un origen entre llaves: se cambia en un
# solo lugar, en Origenes.

@{
    Origenes = @{
        # Una copia sin cambios de los zip de WikDict (CC BY-SA 4.0), con el
        # sha256 fijo: WikDict rearma sus archivos cada mes y no publica sumas.
        # Los de aqui son los del 26 nov 2026 (la fecha de su .ifo).
        DatosDiccionario = 'https://github.com/DuqueOM/yomika-voice/releases/download/datos-diccionario-2026-11'
        # Los del frances (WikDict del 26 nov 2026), en su propio release de datos.
        DatosDiccionarioFr = 'https://github.com/DuqueOM/yomika-voice/releases/download/datos-diccionario-2026-12'
        # Los de aleman, portugues e italiano (WikDict del 26 nov 2026).
        DatosDiccionarioDePtIt = 'https://github.com/DuqueOM/yomika-voice/releases/download/datos-diccionario-2026-12-de-pt-it'
        # Las definiciones en espanol, del Wikcionario por kaikki.org (extraccion
        # del 15 dic 2026), ya filtradas: de 98 MB a 7.
        DatosDiccionarioPropio = 'https://github.com/DuqueOM/yomika-voice/releases/download/datos-diccionario-2026-12-es'
        # Las voces, de una version fija del repositorio oficial de voces de
        # Piper: el commit del 2 nov 2026. Desde el 9 nov ese repositorio
        # reentreno muchas voces medias con fonemas de dos letras en
        # phoneme_id_map, y piper.exe 2023.11.14-2 no las carga ("Phonemes
        # must be one codepoint"): entre ellas es_MX-ald-medium, la mas rapida
        # en espanol. Las de esta version son piper_version 1.0.0, como las
        # que ya funcionan.
        VocesPiper       = 'https://huggingface.co/rhasspy/piper-voices/resolve/e7229f7d33a10e145e109b886d661984201ac3c4'
        # Kokoro-82M v1.0 (Apache 2.0) en ONNX, como lo publica sherpa-onnx, de
        # una version fija. La pronunciacion la pone el espeak-ng de Piper.
        Kokoro           = 'https://huggingface.co/csukuangfj/kokoro-multi-lang-v1_0/resolve/f7b96bb6bef5c5da4d3aa4f4e0498fbbf62dc78b'
        # Los modelos de Bergamot de Mozilla (MPL 2.0), los del registro
        # models.json del 1 dic 2026 marcados como "Release".
        Bergamot         = 'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data'
    }

    # La voz natural para equipos sin tarjeta grafica (ADR 0020).
    Kokoro = @{
        Licencia = 'Apache 2.0'
        Archivos = @(
            @{ Nombre = 'model.onnx'; Bytes = 325560556; Sha256 = 'b40f62b166ac8164b0627ef48a0b358eda0985e272fb03ef5252e7206305da11' }
            @{ Nombre = 'voices.bin'; Bytes = 28200960; Sha256 = '1c5a5b983d3d50d8586d437a51f3faa2da7919ce76a013c081e65671a3447c29' }
            @{ Nombre = 'tokens.txt'; Bytes = 687; Sha256 = '6ebb6bb288f20f3ae8d004d3c2ca27697da27c037d75e81a60e2a6a663f95425' }
            @{ Nombre = 'LICENSE'; Bytes = 11358; Sha256 = 'cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30' }
        )
    }

    Voces = @{
        'es_MX-claude-high'   = @{ Idioma = 'es'; Ruta = 'es/es_MX/claude/high/es_MX-claude-high'; Bytes = 63122309; Sha256 = '3ef40a71ea63852cd8ab7e6fa7d2ecdcfa67a0b47c9c48e3f10e02ee02083ea0'; JsonSha256 = '1afc81f703c0e4cb3b4d7c0dca096b8b54a98806807f0170cf5eb5557723c12d'; Licencia = 'Apache-2.0' }
        # La mas rapida de la espanola alta (lib\ReadAloud.Voices.ps1).
        'es_MX-ald-medium'    = @{ Idioma = 'es'; Ruta = 'es/es_MX/ald/medium/es_MX-ald-medium'; Bytes = 63201294; Sha256 = '019b3803293c93e34a206dd2e53a3889209a514e786fd7144f7b70196c579b63'; JsonSha256 = '5a71498158e04afc8099bfd019c7e87c68eb9d042505a2b1a87e5c1ac2b1a61d'; Licencia = 'Unlicense' }
        'es_ES-davefx-medium' = @{ Idioma = 'es'; Ruta = 'es/es_ES/davefx/medium/es_ES-davefx-medium'; Bytes = 63201294; Sha256 = '6658b03b1a6c316ee4c265a9896abc1393353c2d9e1bca7d66c2c442e222a917'; JsonSha256 = '0e0dda87c732f6f38771ff274a6380d9252f327dca77aa2963d5fbdf9ec54842'; Licencia = 'CC0' }
        'en_US-lessac-high'   = @{ Idioma = 'en'; Ruta = 'en/en_US/lessac/high/en_US-lessac-high'; Bytes = 113895201; Sha256 = '4cabf7c3a638017137f34a1516522032d4fe3f38228a843cc9b764ddcbcd9e09'; JsonSha256 = 'db42b97d9859f257bc1561b8ed980e7fb2398402050a74ddd6cbec931a92412f'; Licencia = 'Blizzard 2013 (research licence)' }
        # La mas rapida de la inglesa: se instala si en este equipo la alta
        # tarda mas que su audio.
        'en_US-lessac-medium' = @{ Idioma = 'en'; Ruta = 'en/en_US/lessac/medium/en_US-lessac-medium'; Bytes = 63201294; Sha256 = '5efe09e69902187827af646e1a6e9d269dee769f9877d17b16b1b46eeaaf019f'; JsonSha256 = 'efe19c417bed055f2d69908248c6ba650fa135bc868b0e6abb3da181dab690a0'; Licencia = 'Blizzard 2013 (research licence)' }
        'en_US-amy-medium'    = @{ Idioma = 'en'; Ruta = 'en/en_US/amy/medium/en_US-amy-medium'; Bytes = 63201294; Sha256 = 'b3a6e47b57b8c7fbe6a0ce2518161a50f59a9cdd8a50835c02cb02bdd6206c18'; JsonSha256 = '95a23eb4d42909d38df73bb9ac7f45f597dbfcde2d1bf9526fdeaf5466977d77'; Licencia = 'see its MODEL_CARD' }
        'en_GB-alba-medium'   = @{ Idioma = 'en'; Ruta = 'en/en_GB/alba/medium/en_GB-alba-medium'; Bytes = 63201294; Sha256 = '401369c4a81d09fdd86c32c5c864440811dbdcc66466cde2d64f7133a66ad03b'; JsonSha256 = 'aa965a2f02ecced632c2694e1fc72bbff6d65f265fab567ca945918c73dd89f4'; Licencia = 'CC BY 4.0' }
        # Bajada el 1 dic 2026 para comprobar sus sumas: piper_version 1.0.0,
        # fonemas de un caracter; piper.exe 2023.11.14-2 la carga.
        'fr_FR-siwis-medium'  = @{ Idioma = 'fr'; Ruta = 'fr/fr_FR/siwis/medium/fr_FR-siwis-medium'; Bytes = 63201294; Sha256 = '641d1ab097da2b81128c076810edb052b385decc8be3381814802a64a73baf99'; JsonSha256 = '39479916c2db192b5ac9764daddd0c744d83e023ad890c6976c0633ae4df8959'; Licencia = 'CC BY 4.0'; Atribucion = 'Trained on the SIWIS French Speech Synthesis Database, https://datashare.is.ed.ac.uk/handle/10283/2353' }
        'de_DE-thorsten-high'   = @{ Idioma = 'de'; Ruta = 'de/de_DE/thorsten/high/de_DE-thorsten-high'; Bytes = 113895201; Sha256 = '9df1c43c61149ef9b39e618e2b861fbe41e1fcea9390b2dac62e8761573ea4f1'; JsonSha256 = '6de734444e4c3f9e33b7ebe2746dbc19b71e85f613e79c65acf623200b99a76a'; Licencia = 'CC0' }
        # La mas rapida de la alemana alta.
        'de_DE-thorsten-medium' = @{ Idioma = 'de'; Ruta = 'de/de_DE/thorsten/medium/de_DE-thorsten-medium'; Bytes = 63201294; Sha256 = '7e64762d8e5118bb578f2eea6207e1a35a8e0c30595010b666f983fc87bb7819'; JsonSha256 = '974adee790533adb273a1ac88f49027d2a1b8f0f2cf4905954a4791e79264e85'; Licencia = 'CC0' }
        'pt_BR-faber-medium'    = @{ Idioma = 'pt'; Ruta = 'pt/pt_BR/faber/medium/pt_BR-faber-medium'; Bytes = 63201294; Sha256 = '858555e3a064209c57088fe6bd70c4c3dc54d03eaa00c45d5ecaf43a33f95aa7'; JsonSha256 = '7e694de195ae3fc36dd732c445eb04fb49b649854893cb5506b978f0d50a1d6f'; Licencia = 'CC0' }
        'it_IT-paola-medium'    = @{ Idioma = 'it'; Ruta = 'it/it_IT/paola/medium/it_IT-paola-medium'; Bytes = 63511038; Sha256 = '6fc918b5a0ea6137382833dddfa567bffbe6a5060c02043c87192ee59c04210c'; JsonSha256 = 'aea19c0a7fce29fbc359b93f10e7902854401e4c95ae2ea328ae516b15d296cf'; Licencia = 'CC0' }
    }

    Idiomas = @{
        es = @{
            Estado       = 'estable'
            Orden        = 1
            Fijo         = $true
            NombreIngles = 'Spanish'
            Voz          = 'es_MX-claude-high'
            VozRapida    = 'es_MX-ald-medium'
            Definiciones = @{
                Id         = 'wikcionario-es'
                Url        = '{DatosDiccionarioPropio}/wikcionario-es.zip'
                Bytes      = 7322670
                Sha256     = '2cc4e0027f8b92c46cf0e88c3b9947c5f7b9914e6fa8319ed2b5faeca3b7c0f1'
                Destino    = 'wikcionario-es'
                Tipo       = 'zip'
                Formato    = 'tsvdef'
                Archivos   = @('definiciones.tsv', 'formas.tsv', 'LICENCIA.txt')
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'Wikcionario (es.wiktionary.org) by its contributors, extracted by kaikki.org'
                Fuente     = 'https://es.wiktionary.org'
            }
        }
        en = @{
            Estado       = 'estable'
            Orden        = 2
            NombreIngles = 'English'
            Voz          = 'en_US-lessac-high'
            VozRapida    = 'en_US-lessac-medium'
            Definiciones = @{
                Id         = 'oewn2025'
                Url        = 'https://en-word.net/downloads/english-wordnet-2025.zip'
                Bytes      = 9616299
                Sha256     = '38b16326159f51853626b7d24a44c453fa88ab33f06fce5ec8fc5996d1c2be93'
                Destino    = 'oewn2025'
                Tipo       = 'zip'
                Formato    = 'wndb'
                Archivos   = @('index.noun', 'index.verb', 'index.adj', 'index.adv', 'data.noun', 'data.verb', 'data.adj', 'data.adv', 'noun.exc', 'verb.exc', 'adj.exc', 'adv.exc')
                # 6.5 MB que la busqueda no usa.
                Excluir    = @('index.sense')
                Licencia   = 'CC BY 4.0'
                Atribucion = 'Open English Wordnet is derived from Princeton WordNet by the Open English Wordnet Community'
                Fuente     = 'https://en-word.net'
            }
        }
        # El primero de los nuevos, como prueba de todo el sistema (ADR 0018,
        # "Los primeros idiomas"). Sin VozRapida por ahora: la siwis ya es
        # media, y una mas liviana se decide con las pruebas de la parte 8.
        # Su traduccion, en los pares fr-en y en-fr; el diccionario llega en la
        # parte 6.
        fr = @{
            Estado       = 'demo'
            Orden        = 3
            NombreIngles = 'French'
            Voz          = 'fr_FR-siwis-medium'
        }
        de = @{
            Estado       = 'demo'
            Orden        = 4
            NombreIngles = 'German'
            Voz          = 'de_DE-thorsten-high'
            VozRapida    = 'de_DE-thorsten-medium'
        }
        pt = @{
            Estado       = 'demo'
            Orden        = 5
            NombreIngles = 'Portuguese'
            Voz          = 'pt_BR-faber-medium'
        }
        it = @{
            Estado       = 'demo'
            Orden        = 6
            NombreIngles = 'Italian'
            # La voz de Piper de Paola no pasa la prueba 2 (2,47 frente a un
            # minimo de 1,75): no se ofrece para leer, solo la de alta calidad.
            # Se instala igual: de ella sale la muestra con la que se prepara
            # esa voz (ADR 0018, "Cambios tras revisarlo con el usuario").
            SoloAlta     = $true
            Voz          = 'it_IT-paola-medium'
        }
    }

    Pares = @{
        # La traduccion de un idioma nuevo va con el ingles en los dos sentidos
        # (Bergamot no tiene pares directos con el espanol: fr -> es pasa por
        # el ingles). La de es-en sigue en config\traduccion.psd1.
        'fr-en' = @{
            Bilingue = @{
                Id         = 'wikdict-fr-en'
                Url        = '{DatosDiccionarioFr}/wikdict-fr-en.zip'
                Bytes      = 4960884
                Sha256     = 'ebedd55bdc39677c5dc0b699d221f830354c9790642b955813f7d36643edb0fd'
                Destino    = 'wikdict-fr-en'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict', 'stardict.syn')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            Traduccion = @{
                Licencia = 'MPL 2.0'
                Piezas   = @(
                    @{ Id = 'bergamot-fren-modelo'; Url = '{Bergamot}/models/fr-en/retrain_hr_EFgIftH_RrCyzl5gjemVNg/exported/model.fren.intgemm.alphas.bin.gz'; Bytes = 23175075; Sha256 = '06b1eeedd3944260d00a393d12ec7192490c5b7c930b97212faf4d5f5c90a2ee'; Destino = 'translateLocally\models\fr-en-base-memory\model.fren.intgemm.alphas.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-fren-lex'; Url = '{Bergamot}/models/fr-en/retrain_hr_EFgIftH_RrCyzl5gjemVNg/exported/lex.50.50.fren.s2t.bin.gz'; Bytes = 2649934; Sha256 = '395aa7767220e1bcfc085f2b2787ff98005d0075e55451f1e0832885e3d9642a'; Destino = 'translateLocally\models\fr-en-base-memory\lex.50.50.fren.s2t.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-fren-vocab'; Url = '{Bergamot}/models/fr-en/retrain_hr_EFgIftH_RrCyzl5gjemVNg/exported/vocab.fren.spm.gz'; Bytes = 409706; Sha256 = '8d15b219ffd32327b4cabf0d94a05a4fecb8923a4f386badbcbe5e86ede453a7'; Destino = 'translateLocally\models\fr-en-base-memory\vocab.fren.spm'; Tipo = 'gz' }
                )
            }
        }
        'en-fr' = @{
            Bilingue = @{
                Id         = 'wikdict-en-fr'
                Url        = '{DatosDiccionarioFr}/wikdict-en-fr.zip'
                Bytes      = 3877443
                Sha256     = '5ed52126e5f28594899a3083215d5a375ef09ad555efe4482f5dd10bd7fc1312'
                Destino    = 'wikdict-en-fr'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            Traduccion = @{
                Licencia = 'MPL 2.0'
                Piezas   = @(
                    @{ Id = 'bergamot-enfr-modelo'; Url = '{Bergamot}/models/en-fr/retrain_hr_NLIxDbE1TBGyOTI-zwZagw/exported/model.enfr.intgemm.alphas.bin.gz'; Bytes = 23045432; Sha256 = '22cdaf3dc9a1da6e5818b5576737182467f3cd97e6fd6f94e4273eb7b56d1e3f'; Destino = 'translateLocally\models\en-fr-base-memory\model.enfr.intgemm.alphas.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-enfr-lex'; Url = '{Bergamot}/models/en-fr/retrain_hr_NLIxDbE1TBGyOTI-zwZagw/exported/lex.50.50.enfr.s2t.bin.gz'; Bytes = 2297334; Sha256 = '055987f0b585b61c4914fb4469e2392fda0b25d3f7784275974f920e7b631997'; Destino = 'translateLocally\models\en-fr-base-memory\lex.50.50.enfr.s2t.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-enfr-vocab'; Url = '{Bergamot}/models/en-fr/retrain_hr_NLIxDbE1TBGyOTI-zwZagw/exported/vocab.enfr.spm.gz'; Bytes = 409706; Sha256 = '5dcadaad8191fb4eb7677bce07098a20221dec95976a4db796f3a17cc82b4541'; Destino = 'translateLocally\models\en-fr-base-memory\vocab.enfr.spm'; Tipo = 'gz' }
                )
            }
        }
        'fr-es' = @{
            Bilingue = @{
                Id         = 'wikdict-fr-es'
                Url        = '{DatosDiccionarioFr}/wikdict-fr-es.zip'
                Bytes      = 2214256
                Sha256     = 'e31e3b91e24aed0e9779170bafbfc1df85e37d98986a5deca24f388847fd2247'
                Destino    = 'wikdict-fr-es'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict', 'stardict.syn')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
        }
        'es-fr' = @{
            Bilingue = @{
                Id         = 'wikdict-es-fr'
                Url        = '{DatosDiccionarioFr}/wikdict-es-fr.zip'
                Bytes      = 693522
                Sha256     = '4609fc0c327b52707f8edf81da5ab6316da754bfd4560c0e3b0736f687e4900b'
                Destino    = 'wikdict-es-fr'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            # es-fr es chico: se completa con el indice inverso del de fr-es.
            Inverso = 'fr-es'
        }
        'de-en' = @{
            Bilingue = @{
                Id         = 'wikdict-de-en'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-de-en.zip'
                Bytes      = 12263007
                Sha256     = 'd62ac2f5aae4e06cca68b9f832efc45ae9ab3e1fc26565b33e543435a130ed66'
                Destino    = 'wikdict-de-en'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict', 'stardict.syn')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            Traduccion = @{
                Licencia = 'MPL 2.0'
                Piezas   = @(
                    @{ Id = 'bergamot-deen-modelo'; Url = '{Bergamot}/models/de-en/retrain_hr2_WZOW24i4QJmIib61LeHfwg/exported/model.deen.intgemm.alphas.bin.gz'; Bytes = 22403755; Sha256 = '38b245bcfc23f6d61fd98a187436ea1320a38f41896df411b103df3e83f51681'; Destino = 'translateLocally\models\de-en-base-memory\model.deen.intgemm.alphas.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-deen-lex'; Url = '{Bergamot}/models/de-en/retrain_hr2_WZOW24i4QJmIib61LeHfwg/exported/lex.50.50.deen.s2t.bin.gz'; Bytes = 2626658; Sha256 = '231e9caf62e0e867775d5f4c1f4cfae21e37c70d9bf2bd628fa468aeeb2ba869'; Destino = 'translateLocally\models\de-en-base-memory\lex.50.50.deen.s2t.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-deen-vocab'; Url = '{Bergamot}/models/de-en/retrain_hr2_WZOW24i4QJmIib61LeHfwg/exported/vocab.deen.spm.gz'; Bytes = 413879; Sha256 = '88dcd7fdbf20dc60837ce837244d0d55b20f7079f2cbd2ba8e63530632028310'; Destino = 'translateLocally\models\de-en-base-memory\vocab.deen.spm'; Tipo = 'gz' }
                )
            }
        }
        'en-de' = @{
            Bilingue = @{
                Id         = 'wikdict-en-de'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-en-de.zip'
                Bytes      = 4097949
                Sha256     = 'bc136bb357659b3e3eae9ea08258561804166db88a58cbda64691925ced063f0'
                Destino    = 'wikdict-en-de'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            Traduccion = @{
                Licencia = 'MPL 2.0'
                Piezas   = @(
                    @{ Id = 'bergamot-ende-modelo'; Url = '{Bergamot}/models/en-de/retrain_hr_fix_names_SCgGhxUPQ2WAECHLRtzrMg/exported/model.ende.intgemm.alphas.bin.gz'; Bytes = 22992073; Sha256 = 'e3a74458faba3ab2752ed8355c5e3979f13395279c8fc1bd3f54a3c2316e4975'; Destino = 'translateLocally\models\en-de-base-memory\model.ende.intgemm.alphas.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-ende-lex'; Url = '{Bergamot}/models/en-de/retrain_hr_fix_names_SCgGhxUPQ2WAECHLRtzrMg/exported/lex.50.50.ende.s2t.bin.gz'; Bytes = 2314750; Sha256 = '0370d79cda6fed5dfa8f9b2a0009459bd2766893825bb5b8b5114169d18da6c4'; Destino = 'translateLocally\models\en-de-base-memory\lex.50.50.ende.s2t.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-ende-vocab'; Url = '{Bergamot}/models/en-de/retrain_hr_fix_names_SCgGhxUPQ2WAECHLRtzrMg/exported/vocab.ende.spm.gz'; Bytes = 413879; Sha256 = '3b2ddbfac73f994f151a8994447d6b3d41ab0d3435da56f79c233f34d03e45c2'; Destino = 'translateLocally\models\en-de-base-memory\vocab.ende.spm'; Tipo = 'gz' }
                )
            }
        }
        'de-es' = @{
            Bilingue = @{
                Id         = 'wikdict-de-es'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-de-es.zip'
                Bytes      = 6680326
                Sha256     = '5d97b5f89fd9521521ac171992f4490de5aa3e3aae5607809aa7ac079ce4b48d'
                Destino    = 'wikdict-de-es'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict', 'stardict.syn')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
        }
        'es-de' = @{
            Bilingue = @{
                Id         = 'wikdict-es-de'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-es-de.zip'
                Bytes      = 616907
                Sha256     = '0507149431da05bba27d37b25c7605e4270187faad1a253ad4cfed74760cf29c'
                Destino    = 'wikdict-es-de'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            Inverso = 'de-es'
        }
        'pt-en' = @{
            Bilingue = @{
                Id         = 'wikdict-pt-en'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-pt-en.zip'
                Bytes      = 338233
                Sha256     = '57c0bfc214068a1ddcbcf5921167878f5e186bfb0c101cd1da03b8f294e3d119'
                Destino    = 'wikdict-pt-en'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            Inverso = 'en-pt'
            Traduccion = @{
                Licencia = 'MPL 2.0'
                Piezas   = @(
                    @{ Id = 'bergamot-pten-modelo'; Url = '{Bergamot}/models/pt-en/retrain_hr_drxrs5bGSsOWvfK9lyZISw/exported/model.pten.intgemm.alphas.bin.gz'; Bytes = 22700409; Sha256 = 'f2d2bb46d452cef561d35504bd198fa6c6ffc47187ee987406a2ac05d9c3935f'; Destino = 'translateLocally\models\pt-en-base-memory\model.pten.intgemm.alphas.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-pten-lex'; Url = '{Bergamot}/models/pt-en/retrain_hr_drxrs5bGSsOWvfK9lyZISw/exported/lex.50.50.pten.s2t.bin.gz'; Bytes = 2487847; Sha256 = 'b31185389533a97177cbf68ea756b78bfbaa24d31a865d72c6ed203fa414b2f6'; Destino = 'translateLocally\models\pt-en-base-memory\lex.50.50.pten.s2t.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-pten-vocab'; Url = '{Bergamot}/models/pt-en/retrain_hr_drxrs5bGSsOWvfK9lyZISw/exported/vocab.pten.spm.gz'; Bytes = 408686; Sha256 = '28c9eb4fb13f8eb661f6bb098560a1bf368d25ff890275028ea9d4f3f97b0416'; Destino = 'translateLocally\models\pt-en-base-memory\vocab.pten.spm'; Tipo = 'gz' }
                )
            }
        }
        'en-pt' = @{
            Bilingue = @{
                Id         = 'wikdict-en-pt'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-en-pt.zip'
                Bytes      = 3022857
                Sha256     = 'dd265726660535c65199137708a1ab5d6fc3ee8c8ea8628a74410f4a0ad2dd73'
                Destino    = 'wikdict-en-pt'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            Traduccion = @{
                Licencia = 'MPL 2.0'
                Piezas   = @(
                    @{ Id = 'bergamot-enpt-modelo'; Url = '{Bergamot}/models/en-pt/retrain_hr_fix_names_Vnb0RUXTTd67hR-oLHM3eg/exported/model.enpt.intgemm.alphas.bin.gz'; Bytes = 23340019; Sha256 = 'afb5ae08a2e40b622cd191584cca1df00721fea43de85cec74191fc180370f08'; Destino = 'translateLocally\models\en-pt-base-memory\model.enpt.intgemm.alphas.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-enpt-lex'; Url = '{Bergamot}/models/en-pt/retrain_hr_fix_names_Vnb0RUXTTd67hR-oLHM3eg/exported/lex.50.50.enpt.s2t.bin.gz'; Bytes = 2117608; Sha256 = '265cff4ca31d3fc95628181de98cf668868b44903d69680284dc456aa4191545'; Destino = 'translateLocally\models\en-pt-base-memory\lex.50.50.enpt.s2t.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-enpt-vocab'; Url = '{Bergamot}/models/en-pt/retrain_hr_fix_names_Vnb0RUXTTd67hR-oLHM3eg/exported/vocab.enpt.spm.gz'; Bytes = 408686; Sha256 = 'c2fbaf26f10563c77fa95cca465ad3666f61dd08bfaef5bb170abd582901f389'; Destino = 'translateLocally\models\en-pt-base-memory\vocab.enpt.spm'; Tipo = 'gz' }
                )
            }
        }
        'pt-es' = @{
            Bilingue = @{
                Id         = 'wikdict-pt-es'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-pt-es.zip'
                Bytes      = 259787
                Sha256     = '2238a7de5f7dea3aa2b88a1827f1fbaae2575a123db9d688571c5fd650f368ac'
                Destino    = 'wikdict-pt-es'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
        }
        'es-pt' = @{
            Bilingue = @{
                Id         = 'wikdict-es-pt'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-es-pt.zip'
                Bytes      = 491089
                Sha256     = '3a5660c9d29aac51a01fa44ca3c0f095d830d592902661e822a2eaf9ebab0f68'
                Destino    = 'wikdict-es-pt'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            Inverso = 'pt-es'
        }
        'it-en' = @{
            Bilingue = @{
                Id         = 'wikdict-it-en'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-it-en.zip'
                Bytes      = 978921
                Sha256     = '589977b210e1f614ee49adb964b9e1a726a7806f8ccb6ee3695d11cd4ac31f27'
                Destino    = 'wikdict-it-en'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            Inverso = 'en-it'
            Traduccion = @{
                Licencia = 'MPL 2.0'
                Piezas   = @(
                    @{ Id = 'bergamot-iten-modelo'; Url = '{Bergamot}/models/it-en/retrain_hr_d1nPDwVeSD6t-HdtWA4xNg/exported/model.iten.intgemm.alphas.bin.gz'; Bytes = 23301774; Sha256 = '0bc7221c2730723ac4477e8aa1d1d5bd0b9c3450cb8d006a6f86fe5da9129c27'; Destino = 'translateLocally\models\it-en-base-memory\model.iten.intgemm.alphas.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-iten-lex'; Url = '{Bergamot}/models/it-en/retrain_hr_d1nPDwVeSD6t-HdtWA4xNg/exported/lex.50.50.iten.s2t.bin.gz'; Bytes = 2532929; Sha256 = '504877085b31edfa3d31a1918a9a42c20fcbf85ff018caf46c54641db5538e62'; Destino = 'translateLocally\models\it-en-base-memory\lex.50.50.iten.s2t.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-iten-vocab'; Url = '{Bergamot}/models/it-en/retrain_hr_d1nPDwVeSD6t-HdtWA4xNg/exported/vocab.iten.spm.gz'; Bytes = 407598; Sha256 = 'df05fae498f519a828eb388cd08ec1b7205a8bcaf2405a5feb9f5e30c49a0977'; Destino = 'translateLocally\models\it-en-base-memory\vocab.iten.spm'; Tipo = 'gz' }
                )
            }
        }
        'en-it' = @{
            Bilingue = @{
                Id         = 'wikdict-en-it'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-en-it.zip'
                Bytes      = 2864963
                Sha256     = 'a2dd989770594074583107d284acabe45be780206f563a677c92c937bbe55649'
                Destino    = 'wikdict-en-it'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            Traduccion = @{
                Licencia = 'MPL 2.0'
                Piezas   = @(
                    @{ Id = 'bergamot-enit-modelo'; Url = '{Bergamot}/models/en-it/retrain_hr_fix_names_GPSr_u8PSmC9fOx1ZDCHoA/exported/model.enit.intgemm.alphas.bin.gz'; Bytes = 23892889; Sha256 = 'cfff470e9f29e27132723589a8bc985648f92773410e5f6fc43293d9e19f97f1'; Destino = 'translateLocally\models\en-it-base-memory\model.enit.intgemm.alphas.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-enit-lex'; Url = '{Bergamot}/models/en-it/retrain_hr_fix_names_GPSr_u8PSmC9fOx1ZDCHoA/exported/lex.50.50.enit.s2t.bin.gz'; Bytes = 2209348; Sha256 = 'cd7ef06c0b872c15286a9796f105eb62693f14665490546ac70ce1c6c8f16d47'; Destino = 'translateLocally\models\en-it-base-memory\lex.50.50.enit.s2t.bin'; Tipo = 'gz' }
                    @{ Id = 'bergamot-enit-vocab'; Url = '{Bergamot}/models/en-it/retrain_hr_fix_names_GPSr_u8PSmC9fOx1ZDCHoA/exported/vocab.enit.spm.gz'; Bytes = 407598; Sha256 = '8f99a6f493bf7e1a03fbba19928d7dc7bf9a1b7938238467f3e80a58c0d50485'; Destino = 'translateLocally\models\en-it-base-memory\vocab.enit.spm'; Tipo = 'gz' }
                )
            }
        }
        'it-es' = @{
            Bilingue = @{
                Id         = 'wikdict-it-es'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-it-es.zip'
                Bytes      = 300743
                Sha256     = '5e01900a53c350378ba9fe47fe9caab4ffe609a8e57c18195a0759e5328cfd22'
                Destino    = 'wikdict-it-es'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
        }
        'es-it' = @{
            Bilingue = @{
                Id         = 'wikdict-es-it'
                Url        = '{DatosDiccionarioDePtIt}/wikdict-es-it.zip'
                Bytes      = 473013
                Sha256     = 'b4d779980d366aab2a5c79cfb43a6196ed3e38b57109eba1cd58d2cd8dd0f2d3'
                Destino    = 'wikdict-es-it'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            Inverso = 'it-es'
        }
        'en-es' = @{
            Bilingue = @{
                Id         = 'wikdict-en-es'
                Url        = '{DatosDiccionario}/wikdict-en-es.zip'
                Bytes      = 3673548
                Sha256     = 'd9ca6c453f286d7458a93465bb5caff5e515610647437467934c308dcc92b083'
                Destino    = 'wikdict-en-es'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
        }
        'es-en' = @{
            Bilingue = @{
                Id         = 'wikdict-es-en'
                Url        = '{DatosDiccionario}/wikdict-es-en.zip'
                Bytes      = 987049
                Sha256     = '883a8cd25c9ba918dc390abdcd676f8b8885f2f0ac685e4a2a0c5bd12fb4d9ea'
                Destino    = 'wikdict-es-en'
                Tipo       = 'zip'
                Formato    = 'stardict'
                Archivos   = @('stardict.ifo', 'stardict.idx', 'stardict.dict')
                Excluir    = @()
                Licencia   = 'CC BY-SA 4.0'
                Atribucion = 'WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente     = 'https://www.wikdict.com'
            }
            # es-en es chico (22 129 entradas, sin "orilla" ni "informe"): se
            # completa con el indice inverso del diccionario de en-es, en
            # diccionario\inverso\es-en.tsv.
            Inverso = 'en-es'
            # El indice ya armado (tools\armar_indice_inverso.ps1 con el
            # wikdict-en-es.zip de arriba), comprimido, en el release de
            # datos: armarlo tarda 21 s en un equipo normal y 6.5 min en uno
            # lento. setup.ps1 lo baja si sirve (el mismo formato,
            # Version = $script:RA_DictReverseVersion, y el mismo
            # wikdict-en-es.zip, DesdeSha256); si no, o si la descarga falla,
            # lo arma. Es una obra derivada de WikDict: CC BY-SA 4.0.
            InversoArmado = @{
                Id          = 'inverso-es-en'
                Url         = '{DatosDiccionario}/es-en.tsv.gz'
                Bytes       = 931057
                Sha256      = 'b94ce2ad97824e4edb69787f46bef697fce07d1cd7c42cb64d828d9c1cfb49f6'
                Tipo        = 'gz'
                Version     = 1
                DesdeSha256 = 'd9ca6c453f286d7458a93465bb5caff5e515610647437467934c308dcc92b083'
                Claves      = 92206
                Sha256Tsv   = 'c9dd01bd6bec227ff24c526e9a78ad2c99b9e68c3d84e1ad644c299d6f04a0a2'
                Licencia    = 'CC BY-SA 4.0'
                Atribucion  = 'Index derived from WikDict by Karl Bartel, from Wiktionary data via DBnary'
                Fuente      = 'https://www.wikdict.com'
            }
        }
    }
}
