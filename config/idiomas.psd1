#
# Lo que hay para cada idioma y para cada par de idiomas: los paquetes de
# idiomas (docs\adr\0018-paquetes-de-idiomas.md) y el diccionario del panel
# (docs\adr\0017-diccionario-en-el-panel.md). Las voces siguen en setup.ps1 y
# los traductores en config\traduccion.psd1 hasta que sus partes de la fase 3
# los traigan aqui, al idioma o al par que les toca.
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
#                 equipo lento (lib\ReadAloud.Voices.ps1)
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
        # "Los primeros idiomas"). Por ahora solo su deteccion: la voz, la
        # traduccion y el diccionario llegan en las partes 4 a 6.
        fr = @{
            Estado       = 'beta'
            Orden        = 3
            NombreIngles = 'French'
            Voz          = 'fr_FR-siwis-medium'
        }
    }

    Pares = @{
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
