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
#   Estado        'estable' (con las pruebas de calidad de es-en) o 'beta'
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
#   Formato     como se lee: 'wndb' (WordNet) o 'stardict'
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
        DatosDiccionario = 'https://github.com/DuqueOM/read_aloud/releases/download/datos-diccionario-2026-11'
        # Los del frances (WikDict del 26 nov 2026), en su propio release de datos.
        DatosDiccionarioFr = 'https://github.com/DuqueOM/read_aloud/releases/download/datos-diccionario-2026-12'
        # Las voces, de una version fija del repositorio oficial de voces de
        # Piper: el commit del 2 nov 2026. Desde el 9 nov ese repositorio
        # reentreno muchas voces medias con fonemas de dos letras en
        # phoneme_id_map, y piper.exe 2023.11.14-2 no las carga ("Phonemes
        # must be one codepoint"): entre ellas es_MX-ald-medium, la mas rapida
        # en espanol. Las de esta version son piper_version 1.0.0, como las
        # que ya funcionan.
        VocesPiper       = 'https://huggingface.co/rhasspy/piper-voices/resolve/e7229f7d33a10e145e109b886d661984201ac3c4'
        # Los modelos de Bergamot de Mozilla (MPL 2.0), los del registro
        # models.json del 1 dic 2026 marcados como "Release".
        Bergamot         = 'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data'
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
    }

    Idiomas = @{
        es = @{
            Estado       = 'estable'
            Orden        = 1
            Fijo         = $true
            NombreIngles = 'Spanish'
            Voz          = 'es_MX-claude-high'
            VozRapida    = 'es_MX-ald-medium'
            # Sin definiciones libres en el formato que se lee hoy.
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
            Estado       = 'beta'
            Orden        = 3
            NombreIngles = 'French'
            Voz          = 'fr_FR-siwis-medium'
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
