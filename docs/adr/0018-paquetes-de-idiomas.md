# 0018. Paquetes de idiomas: más idiomas para la voz, la traducción y el diccionario

- **Estado:** aceptada el 30 de noviembre de 2026, con las decisiones del
  usuario de ese día (ver «Decisiones del usuario»); sin preguntas abiertas.
  Implementada en la 1.6.0, solo con el francés y en demo (ver
  «Implementación»).
- **Fecha:** 30 de noviembre de 2026

## Contexto

Hoy Read Aloud solo lee, traduce y busca palabras en español y en inglés. El
30 de noviembre el usuario propuso que el instalador tenga un paso para elegir
los idiomas de la voz y de la traducción, con el español y el inglés primero, y
que el resto lleve la etiqueta «beta»: para el par es-en hubo pruebas de
calidad ([0016](0016-traduccion-local.md), [0017](0017-diccionario-en-el-panel.md))
y para los demás todavía no. El 28 de noviembre había pedido que los idiomas,
la traducción y el diccionario se elijan al instalar y se activen en Ajustes
(0017, «Después: paquetes de idiomas»).

Las reglas son las de siempre: sin conexión, sin cuentas ni claves, con
fuentes libres, y el nivel básico sin Python.

Este ADR junta lo que hay para cada idioma, lo que falta en la app y una
propuesta. Todo se sacó de páginas y catálogos oficiales, sin bajar modelos.

## Fuentes (consultadas el 30 de noviembre de 2026)

| Qué | Fuente | Fecha de los datos |
|---|---|---|
| Voces de Piper | [`rhasspy/piper-voices`](https://huggingface.co/rhasspy/piper-voices): `voices.json` y el `MODEL_CARD` y el `.onnx.json` de cada voz | último commit `a2a2ad27`, 30 nov 2026 |
| Historia de las voces | la lista de commits del mismo repositorio (API de Hugging Face) | 9 a 30 nov 2026 |
| Motor de Piper | [`OHF-Voice/piper1-gpl`](https://github.com/OHF-Voice/piper1-gpl): releases y `CHANGELOG.md`; [`rhasspy/piper`](https://github.com/rhasspy/piper/blob/2023.11.14-2/src/cpp/piper.cpp), etiqueta `2023.11.14-2`, `src/cpp/piper.cpp` | v1.8.0, 4 sep 2026 |
| Modelos de Bergamot | [registro de modelos de Mozilla](https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/db/models.json) (`models.json`), y el README de [`mozilla/firefox-translations-models`](https://github.com/mozilla/firefox-translations-models), archivado | generado el 30 nov 2026, 00:42 UTC |
| Hy-MT2 | [`tencent/Hy-MT2-1.8B-GGUF`](https://huggingface.co/tencent/Hy-MT2-1.8B-GGUF) y [`tencent/Hy-MT2-7B-GGUF`](https://huggingface.co/tencent/Hy-MT2-7B-GGUF): README, `LICENSE.txt` y lista de archivos | 8 sep y 26 may 2026 |
| Otros traductores | las fichas de `Helsinki-NLP/opus-mt-es-fr`, `facebook/nllb-200-distilled-600M`, `google/madlad400-3b-mt` y `google/translategemma-4b-it` en Hugging Face; el índice de Argos Translate ([`argospm-index`](https://github.com/argosopentech/argospm-index)) | 30 nov 2026 |
| WikDict | [página de descargas](https://www.wikdict.com/page/download) y [carpeta StarDict](https://download.wikdict.com/dictionaries/stardict/) (tamaños con peticiones `HEAD`) | archivos del 26 nov 2026 |
| Definiciones | [Open Multilingual Wordnet](https://omwn.org/omw1.html) y su [release v2.0](https://github.com/omwn/omw-data/releases/tag/v2.0) (`index.toml`); [kaikki.org](https://kaikki.org/) (wiktextract) | OMW 2.0: 1 feb 2026; kaikki: extracción del 2 nov 2026 |
| Qwen3-TTS | ficha de [`Qwen/Qwen3-TTS-12Hz-1.7B-Base`](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-1.7B-Base) | 23 ene 2026 |
| Inno Setup | [sección `[Components]`](https://jrsoftware.org/ishelp/topic_componentssection.htm) | 30 nov 2026 |
| Grabaciones de referencia para las pruebas | [`google/fleurs`](https://huggingface.co/datasets/google/fleurs) en Hugging Face, CC BY 4.0, sin acceso restringido | 15 may 2026 |

Los tamaños van en MB de 1 000 000 de bytes, como los da el servidor.

## Lo que se encontró

### 1. Voces de Piper

`voices.json` tiene **190 voces en 58 idiomas**: 14 de calidad *high*, 136
*medium*, 26 *low* y 14 *x_low*. Una *medium* pesa de 63 a 79 MB; una *high*,
de 114 a 137 MB (salvo `es_MX-claude-high`, de 63 MB); una *x_low*, de 21 a
28 MB.

**Hallazgo que afecta ya a la 1.4 y a la 1.5.** Desde el 9 de noviembre se
reentrenaron muchas voces *medium* (commit «Retrain voices from the rdh and
hifi_tts_92 bases», del 9 nov, y otros 15 hasta el 30). Sus `.onnx.json` traen
ahora `"piper_version": "1.5.0"`, una lista `vowel_clusters` y claves de dos
letras en `phoneme_id_map` (`aɪ`, `aʊ`, `ɔɪ`, `eɪ`, `oʊ`), y su `MODEL_CARD`
dice «Requires Piper 1.5 or higher». El piper.exe que usa la app es el
2023.11.14-2, y su `piper.cpp` (líneas 77 a 91) se niega a cargar una voz con
claves de más de una letra: lanza «Phonemes must be one codepoint (phoneme id
map)». No lo probé ejecutando Piper; es lo que dice ese código. **Hoy son 80
de las 190 voces**; en la revisión del 2 de noviembre eran 18 de 178.

- `setup.ps1` baja las voces de `resolve/main`, sin fijar la versión ni
  comprobar el sha256. Cuatro voces de su catálogo ya son de las nuevas:
  `es_MX-ald-medium` (la voz rápida en español para un equipo lento, de
  `lib/ReadAloud.Voices.ps1`), `es_ES-davefx-medium`, `en_US-amy-medium` y
  `en_GB-alba-medium`. Las que se instalan por defecto (`es_MX-claude-high`,
  `en_US-lessac-high`) y la rápida inglesa (`en_US-lessac-medium`) no
  cambiaron desde 2023 y 2024.
- En un equipo lento, `Use-FasterVoice` (1.5.0) instalaría
  `es_MX-ald-medium`, la medida fallaría y se quedaría la voz lenta. Quien
  instale a mano una de esas cuatro (también en la 1.4.1) tendría un Piper que
  no arranca con ella.
- El commit `e7229f7d33a10e145e109b886d661984201ac3c4` (2 nov 2026, «Update
  rdh») es el último antes del cambio. Ahí esas voces son las de antes
  (`piper_version` 1.0.0 o 1.3.0, sin claves de dos letras). Bajar de
  `resolve/e7229f7d.../` en vez de `resolve/main/` lo arregla. Ese arreglo va
  en la 1.5.0, no en esta fase.
- En este equipo las cinco voces instaladas son anteriores al cambio y cargan
  bien.

En la revisión `e7229f7d`, de los idiomas candidatos de abajo solo quedan con
claves de dos letras `it_IT-serena-*` (agregadas en agosto, ya con Piper 1.5),
`nl_BE-rdh-medium`, las dos chinas con pinyin y la japonesa.

**El motor nuevo.** piper1-gpl (la continuación de Piper) publica desde la 1.5.0
(17 jul 2026) un programa en C++, `libpiper`, que sí lee estas voces, y desde
la 1.7.0 también japonés. Pero solo publica ruedas de Python; para Windows no
hay un ejecutable ya compilado, y su licencia es GPLv3. Pasarse a él es una
decisión aparte (ver «Alternativas»).

### 2. Traducción sin conexión

**Bergamot.** El repositorio `firefox-translations-models` está archivado; los
modelos están ahora en el almacenamiento de Mozilla, descritos en
`models.json`. Los que usa la app (`models/en-es/retrain_hr_fix_names_CUAEXUHoQum...`
y `models/es-en/retrain_hr_HbNjJ60B...`) son los que el registro marca como
publicados para es-en.

- 118 pares, de 60 códigos de idioma (contando variantes como `zh_hant`, `nb`,
  `nn`). **Todos tienen el inglés de un lado:** no hay ningún par directo
  entre otros dos idiomas. 54 idiomas tienen publicados los dos sentidos.
- Para traducir entre el español y otro idioma X hay que encadenar dos
  modelos (X → en → es). El es-en ya está instalado, así que cada idioma nuevo
  solo agrega X-en y en-X: unos **51 MB** por idioma con `base-memory`. Con
  Bergamot cada paso cuesta unos 0.01 s (0016).
- Licencia: MPL 2.0, como los de es-en.
- El registro trae notas de Mozilla sobre su propio conjunto de prueba
  (`flores200-plus`, COMET-22). Sirven para comparar un idioma con otro, no con
  nuestras notas de jueces: es-en saca 0.857 y en-es 0.854.
- Algunos modelos tienen dos vocabularios (`srcvocab` y `trgvocab`; por
  ejemplo, en-ja). `setup.ps1` escribe hoy un solo vocabulario dos veces en la
  configuración de translateLocally: habría que cambiarlo. Además, en ja-en,
  zh-en, ko-en, en-ko y en-ru la versión para el escritorio es la arquitectura
  `base`, más grande (de 33 a 50 MB los que medí). Ninguno de los modelos
  nuevos se probó todavía con translateLocally.

**Hy-MT2.** Sus fichas dicen que los tres tamaños traducen entre 33 idiomas;
su tabla de idiomas tiene 38 filas, entre ellas el chino tradicional, el
cantonés, el tibetano, el kazajo, el mongol y el uigur. Traduce **directo
entre cualquier par**, sin pasar por el inglés, y con los mismos archivos que
ya baja la app (1.13 GB el 1.8B y 4.62 GB el 7B):
ningún idioma nuevo agrega descarga. La licencia es Apache 2.0, sin las
exclusiones de territorio de HY-MT1.5 (lo comprobé en `LICENSE.txt`). La ficha
pide escribir el nombre completo de los idiomas en la instrucción («into
Portuguese»), así que la app necesita una tabla de nombres. No hay notas
oficiales por idioma que sirvan para nuestro uso: la calidad se mide con la
prueba de abajo.

**Otros traductores locales.** Ninguno vale la pena hoy:

| Opción | Licencia | Por qué no |
|---|---|---|
| OPUS-MT (Helsinki-NLP), pares directos como es-fr, es-de, es-it | Apache 2.0 en sus fichas | Necesitan Marian o CTranslate2 (Python); sería un tercer motor solo para quitar el paso por el inglés de Bergamot |
| Argos Translate | MIT | Python y CTranslate2; también pasa por el inglés, salvo es-pt y pt-es |
| NLLB-200 | CC BY-NC 4.0 | No permite uso comercial |
| MADLAD-400 3B | Apache 2.0 | Más grande que Hy-MT2 1.8B (3 000 millones de parámetros), sin GGUF oficial y sin medir |
| TranslateGemma 4B | Condiciones de Gemma, repositorio con acceso restringido | Ya descartado en 0016 por pedir cuenta |

### 3. Diccionario

**WikDict** publica 452 diccionarios StarDict entre 27 idiomas, todos del 26 de
noviembre de 2026, con licencia CC BY-SA 4.0. Tienen el mismo formato que los
de en-es y es-en (0017), así que un par nuevo es una fila en el catálogo. Los
tamaños cambian mucho: `de-en` pesa 12.26 MB y `pt-es`, 0.26 MB (es-en, con
22 129 entradas, pesa 0.99 MB). Para los pares chicos sirve el índice inverso
de la 0017, armado desde el otro sentido.

**Definiciones en el propio idioma.** Open English WordNet es solo inglés. Lo
que hay para los demás:

- **Open Multilingual Wordnet 2.0** (1 feb 2026): unas 30 wordnets, cada una
  con su licencia (CC BY 3.0 la española del MCR, CeCILL-C la francesa WOLF,
  CC BY-SA la portuguesa OpenWN-PT, CC BY 3.0 la italiana MultiWordNet,
  CC BY-SA 4.0 la neerlandesa). Van en WN-LMF (XML), no en el formato WNDB que
  ya se lee. La página de OMW 1 dice que se centran en las palabras de cada
  synset y que no traen lo demás, por ejemplo las definiciones de la wordnet
  española: sirven como sinónimos, no como diccionario. En la 2.0 el archivo
  español pasó de 1.2 a 3.2 MB, así que puede que ya traiga definiciones: hay
  que abrirlo para saberlo. La alemana (OdeNet, CC BY-SA 4.0) no está en OMW.
- **Wiktionary de cada idioma**, extraído por kaikki.org (CC BY-SA y GFDL,
  como Wiktionary). Sentidos de palabras del propio idioma: español 1 039 042
  (783 983 de ellos son verbos, casi todos formas conjugadas), francés
  2 657 554, alemán 3 236 768, portugués 566 201, italiano 715 527. El de
  español pesa 1.4 GB en JSONL: habría que filtrarlo y armar un StarDict
  chico al publicar, como el índice inverso de la 0017. Su tamaño final está
  por medir.
- **Sin fuente nueva:** la definición en inglés, buscando la traducción
  inglesa de la palabra (WikDict X-en) en WordNet. Es lo que ya hace la 0017
  con las palabras en español.

### 4. Lo que hoy solo sirve en inglés y español

En la rama `v1.5.0` hay unas 170 líneas en 13 archivos con `'es'`, `'en'`,
`VoiceEs`, `VoiceEn`, `Spanish` o `English` escritos a mano. Lo principal:

| Parte | Dónde | Qué pasa con otro idioma |
|---|---|---|
| Detección del idioma | `Get-LanguageProfile` y `Get-DocumentLanguage` (`lib/ReadAloud.Text.ps1`, líneas 66 a 133): listas de palabras funcionales de es y en, letras propias del español y terminaciones de los dos | Solo devuelve `es`, `en` o `unknown`. Un texto en francés sale `unknown` (y se lee con el idioma de respaldo) o, peor, `es` |
| Idioma forzado | `-Language Spanish/English` en `read_aloud.ps1` y `Split-IntoLanguageSegments` | Solo esos dos nombres |
| Corte de frases | `$script:RA_Abbreviations` (líneas 145 a 155): abreviaturas de es y en | «M.», «Mme» o «z. B.» cortarían la frase donde no termina; `¿` y `¡` ya se tratan aparte |
| Unidades, flechas, barras | `Expand-Units` y `Normalize-ForSpeech` (líneas 515 a 635) | El caso que no es `es` dice las palabras en inglés: «produces», «to», «slash» |
| Números | Los lee espeak-ng dentro de Piper, en el idioma de la voz | Sirve para los idiomas de espeak sin código nuevo; falta oírlo |
| Pronunciación | `config/terms_es.tsv` y `terms_en.tsv`, y `Expand-EnglishTerms` | Un idioma nuevo necesita su `terms_xx.tsv` para los términos en inglés |
| Voces de Piper | `VoiceEs` y `VoiceEn` (`config/settings.psd1`, líneas 14 y 15); `$voiceCatalog` y `Use-FasterVoice` en `setup.ps1`; `RA_FasterVoices`, `Get-VoiceMeasureTexts` y `Get-SlowVoiceAdvice` en `lib/ReadAloud.Voices.ps1` | Hay un ajuste por idioma escrito a mano y textos de medida solo en es y en |
| Voz propia | `IDIOMAS = {"es": "Spanish", "en": "English"}` en `lib/servidor_qwen.py` | Qwen3-TTS lee 10 idiomas (chino, inglés, japonés, coreano, alemán, francés, ruso, portugués, español e italiano), pero la voz propia se afinó con grabaciones en es y en: en otro idioma no se sabe cómo suena |
| Traducción | `config/traduccion.psd1` (los modelos de en-es y es-en) y la plantilla de translateLocally en `setup.ps1` | Sin cadena X → en → es; «al otro idioma» supone que hay solo dos |
| Diccionario | `config/idiomas.psd1` | Ya va por idioma y por par: hoy `en`, `es`, `en-es` y `es-en` |
| Interfaz | `lib/ReadAloud.Strings.ps1`: cada texto en español es la clave y tiene su traducción al inglés | El idioma de la interfaz es otra cosa y puede seguir en es y en. Lo que hay que cambiar son los textos que nombran idiomas: «Voz de Piper en español», «Selecciona un texto en inglés o en español...», «Traducción rápida entre inglés y español» en el instalador |

## Los idiomas candidatos

Hay 12 idiomas con todo (voz de Piper, Bergamot en los dos sentidos, Hy-MT2 y
WikDict con el español): alemán, checo, chino, francés, indonesio, italiano,
japonés, neerlandés, polaco, portugués, ruso y turco. Otros 9 tienen todo menos
Hy-MT2 (búlgaro, catalán, danés, estonio, finés, griego, lituano, noruego y
sueco). A continuación, los que reviso en detalle.

En cada tabla:

- La voz es la que propongo por defecto, de la revisión `e7229f7d` (la que
  funciona con el piper.exe actual), con su licencia según su `MODEL_CARD`.
- La descarga de Bergamot es X-en más en-X (archivos `.gz`).
- WikDict: X-es / es-X / X-en / en-X (archivos `.zip`).
- El total es lo que se baja para ese idioma en el nivel básico. El nivel
  alto (Hy-MT2) no agrega nada.

### Francés (fr)

| | |
|---|---|
| Voz | `fr_FR-siwis-medium`, 63.2 MB, CC BY 4.0. Otras: `fr_FR-upmc-medium` (2 voces, 76.7 MB, CC BY-SA 4.0) y `fr_FR-mls-medium` (125 voces, 76.7 MB, CC BY 4.0, también sirve desde `main`). No hay *high*. `fr_FR-tom-medium` es AGPLv3: mejor no |
| Traducción con el español | Bergamot en cadena por el inglés; Hy-MT2 directo |
| Traducción con el inglés | Bergamot directo: 52.0 MB; COMET de Mozilla fr-en 0.886, en-fr 0.865 |
| Diccionario | 2.21 / 0.69 / 4.96 / 3.88 MB. Definiciones: WOLF (CeCILL-C, 59 091 synsets, sobre todo sinónimos) o Wiktionary en francés (2.66 millones de sentidos) |
| Falta en la app | Perfil de detección, abreviaturas (M., Mme, p. ex.), unidades y flechas en francés, `terms_fr.tsv`, textos de medida |
| Total | unos 127 MB |

### Alemán (de)

| | |
|---|---|
| Voz | `de_DE-thorsten-high`, 113.9 MB, CC0, sin cambios desde 2023 (sirve también desde `main`). La rápida: `de_DE-thorsten-medium`, 63.2 MB, CC0 |
| Traducción con el español | Bergamot en cadena; Hy-MT2 directo |
| Traducción con el inglés | Bergamot: 51.1 MB; COMET de-en 0.881, en-de 0.867 |
| Diccionario | 6.68 / 0.62 / 12.26 / 4.10 MB, el más grande. Definiciones: OdeNet (CC BY-SA 4.0, WN-LMF) o Wiktionary en alemán (3.24 millones) |
| Falta en la app | Perfil (ä, ö, ü, ß), abreviaturas (z. B., usw., Nr.), unidades, `terms_de.tsv`. Los sustantivos con mayúscula no afectan el corte de frases: la regla mira si lo que sigue va en minúscula |
| Total | unos 189 MB con la *high* (138 MB con la *medium*) |

### Portugués (pt)

| | |
|---|---|
| Voz | `pt_BR-faber-medium`, 63.2 MB, CC0. Otras de Brasil: `pt_BR-cadu-medium` y `pt_BR-jeff-medium` (CC0). De Portugal: `pt_PT-tugão-medium` (CC0). No hay *high* |
| Traducción con el español | Bergamot en cadena; Hy-MT2 directo |
| Traducción con el inglés | Bergamot: 51.5 MB; COMET pt-en 0.887, en-pt 0.889 (las más altas de estos ocho idiomas) |
| Diccionario | 0.26 / 0.49 / 0.34 / 3.02 MB: el pt-es es muy chico, habrá que completarlo con el índice inverso de es-pt. Definiciones: OpenWN-PT (CC BY-SA, 43 895 synsets) o Wiktionary en portugués (566 mil) |
| Falta en la app | Lo mismo que el francés, y lo más difícil: distinguirlo del español («de», «que», «a», «para», «com»/«con») |
| Total | unos 119 MB |

### Italiano (it)

| | |
|---|---|
| Voz | `it_IT-paola-medium`, 63.5 MB; su `MODEL_CARD` remite a la licencia de su conjunto de datos (`paolapersico1/Voice-Dataset-Italian`), que hay que revisar. La mejor, `it_IT-serena-high` (114.2 MB, CC BY 4.0), necesita Piper 1.5, también en la revisión fija |
| Traducción con el español | Bergamot en cadena; Hy-MT2 directo |
| Traducción con el inglés | Bergamot: 52.7 MB; COMET it-en 0.869, en-it 0.866 |
| Diccionario | 0.30 / 0.47 / 0.98 / 2.86 MB. Definiciones: MultiWordNet (CC BY 3.0, 35 001 synsets) o Wiktionary en italiano (716 mil) |
| Falta en la app | Como el portugués: se parece mucho al español |
| Total | unos 121 MB |

### Neerlandés (nl)

| | |
|---|---|
| Voz | `nl_NL-pim-medium`, 63.5 MB, CC0; de Bélgica, `nl_BE-nathalie-medium` (CC0) |
| Traducción | Bergamot: 51.7 MB (COMET nl-en 0.866, en-nl 0.865); Hy-MT2 directo |
| Diccionario | 1.00 / 0.49 / 1.57 / 2.45 MB; Open Dutch WordNet (CC BY-SA 4.0) |
| Total | unos 121 MB |

### Polaco (pl)

| | |
|---|---|
| Voz | `pl_PL-bass-high`, 114.2 MB, Apache 2.0, sirve desde `main`. La rápida: `pl_PL-gosia-medium`, 63.2 MB, CC0 |
| Traducción | Bergamot: 50.4 MB (COMET pl-en 0.847, en-pl 0.868); Hy-MT2 directo |
| Diccionario | 1.65 / 0.62 / 2.96 / 3.72 MB; plWordNet en OMW es solo una parte |
| Total | unos 174 MB con la *high* (123 MB con la *medium*) |

### Catalán (ca)

| | |
|---|---|
| Voz | `ca_ES-upc_ona-medium`, 63.2 MB, CC BY-SA 3.0 ES |
| Traducción | Bergamot: 51.2 MB (COMET ca-en 0.878, en-ca 0.870). **Hy-MT2 no lo tiene:** solo nivel básico |
| Diccionario | 1.82 / 0.46 / 1.55 / 1.96 MB; MCR catalán (CC BY 3.0) |
| Falta en la app | El más difícil de separar del español |
| Total | unos 120 MB |

### Ruso (ru)

| | |
|---|---|
| Voz | `ru_RU-denis-medium` o `ru_RU-dmitri-medium`, 63.2 MB, CC0. `ru_RU-ruslan-medium` es no comercial e `irina` no dice licencia |
| Traducción | Bergamot: 57.9 MB (para el escritorio, en-ru es `base`, 32.5 MB); COMET ru-en 0.850, en-ru 0.876; Hy-MT2 directo |
| Diccionario | 0.57 / 0.57 / 1.26 / 4.02 MB; sin wordnet libre en OMW |
| Falta en la app | Se detecta fácil por el alfabeto cirílico; el resto, como los demás |
| Total | unos 128 MB |

### Chino y japonés (zh, ja): para más adelante

Las voces buenas necesitan otro fonetizador (`pinyin` desde Piper 1.4 y
`japanese` desde la 1.7). La única voz china con espeak (`zh_CN-huayan-medium`)
no dice licencia, y la japonesa es CC BY-NC-SA 4.0. Los modelos de Bergamot
pesan ahí de 36 a 50 MB por sentido (en el escritorio, zh-en y ja-en son
`base`), y en-ja lleva dos vocabularios. Las frases no llevan espacios y
terminan en `。！？`, así que habría que rehacer `Split-IntoSentences` y la
búsqueda de palabras del diccionario. Checo, turco e indonesio también tienen
todas las piezas; no los revisé en detalle (turco e indonesio tienen una sola
voz).

## Propuesta

### Qué es un paquete

Todo se describe en `config/idiomas.psd1`, que ya está pensado por idioma y
por par. Cada pieza lleva origen, tamaño, sha256, licencia y atribución, como
las de la 0016 y la 0017.

- **Por idioma:** la voz de Piper por defecto y la rápida; el perfil de
  detección (palabras funcionales, letras, terminaciones, abreviaturas); las
  palabras de la normalización (unidades, flechas, «barra»); su
  `terms_xx.tsv`; los textos de medida de la voz; el nombre del idioma en
  inglés para Hy-MT2; las definiciones, si hay; y `Estado = 'beta'` o
  `'estable'`.
- **Por par con el inglés:** los modelos de Bergamot X-en y en-X, y los
  WikDict X-en y en-X.
- **Por par con el español:** solo WikDict (X-es y es-X). La traducción va en
  cadena por el inglés con Bergamot, o directa con Hy-MT2.
- **Las voces se bajan de una revisión fija**, con sha256. Hoy, la
  `e7229f7d33a10e145e109b886d661984201ac3c4`. Cambiarla es un cambio del
  catálogo, con su prueba de escucha.
- Las palabras de cada idioma (con tildes) no van en los `.ps1` ni en los
  `.psd1`, que son ASCII, sino en archivos de datos en UTF-8, como
  `terms_es.tsv`.

### Ajustes y detección con varios idiomas

- `Voices = @{ es = 'es_MX-claude-high'; en = 'en_US-lessac-high'; fr = ... }`
  en vez de `VoiceEs` y `VoiceEn`, leyendo los viejos para no perder la
  configuración (ya estaba en la 0017). `Languages` dice qué idiomas están
  instalados y activos.
- **Detección:** primero el alfabeto (cirílico, griego, chino, japonés), que
  decide solo. Después, un puntaje por idioma activo con el mismo método de
  hoy (palabras funcionales, letras y terminaciones, divididos entre las
  palabras), y gana el primero si le saca margen al segundo. Una palabra
  funcional solo cuenta para un idioma si no lo es también de otro idioma
  activo: es la misma regla que hoy deja fuera «a», «no» y «me». Como solo
  compiten los idiomas instalados, quien no instala el portugués no tiene
  confusiones entre portugués y español. Punto de partida para las listas:
  stopwords-iso (MIT), recortadas a mano.
- **Traducción:** al idioma principal (ver abajo); si el texto ya está en él,
  al segundo idioma. La etiqueta del reproductor («Traducción · auto › ES»)
  ya muestra el destino.
- **La voz propia** sigue solo en es y en. Probarla en otro idioma es fácil
  (`IDIOMAS` en `servidor_qwen.py`), pero se juzga de oído y queda para
  después.

### El idioma principal

Es el idioma al que se traduce y en el que el diccionario da la traducción de
una palabra. El usuario pidió (30 nov) que sea el que se elige al empezar el
instalador, y que se pueda cambiar en Ajustes.

**Cómo está hoy:**

- El instalador pregunta su idioma al empezar (`[Languages]`: español o
  inglés), pero no se lo pasa a la app. Solo lo usa para sus propios textos.
- Ajustes tiene «Idioma de la aplicación» (`Language`: `auto`, `es` o `en`).
  `auto` sigue el idioma de Windows.
- La interfaz solo existe en español y en inglés (`lib/ReadAloud.Strings.ps1`
  y los dos `.isl` del instalador).

**Opciones:**

- **A. Un solo ajuste:** el idioma principal es el de la aplicación. Es lo más
  simple, pero solo puede ser es o en, porque la interfaz no existe en otros
  idiomas. Quien hable portugués no podría traducir al portugués.
- **B. Dos ajustes, unidos por defecto:** `Language` sigue siendo el de la
  interfaz, y `MainLanguage` es el de la traducción. Por defecto
  `MainLanguage = 'auto'`, que quiere decir «el mismo que la aplicación».
  Puede ser cualquier idioma instalado, también uno beta.

**Decisión: B** (recomendada, y elegida por el usuario el 30 nov). Para casi
todos es una sola elección, la del instalador. Y deja traducir a un idioma en
el que todavía no está la interfaz.

- **En el instalador:** el idioma que se elige al empezar llega a `setup.ps1`
  (`ActiveLanguage` en `[Code]`, como `-UiLanguage es`) y se guarda en
  `ajustes.json` como `Language`, en vez de `auto`. La página «Idiomas» dice
  «Idioma principal: Español (el de este asistente; se cambia en Ajustes)».
- **En Ajustes:** debajo de «Idioma de la aplicación», «Idioma principal
  (traducción y diccionario)», con «Como la aplicación» y la lista de los
  idiomas instalados. Cambiar la interfaz reinicia el lector, como hoy;
  cambiar el idioma principal no lo reinicia.
- **El segundo idioma:** si el texto ya está en el idioma principal, se
  traduce al inglés; si el principal es el inglés, al español.
  `SecondLanguage = 'auto'`, con la misma lista en Ajustes.
- El diccionario da la traducción en el idioma principal. Las definiciones
  salen en ese idioma si hay fuente; si no, en inglés (WordNet).
- Traducir la interfaz a más idiomas es otra cosa: no entra en esta fase.

### Elegir los idiomas en el asistente de Inno Setup

Con la sección `[Components]` de Inno Setup, que trae casillas y el tamaño de
cada una (`ExtraDiskSpaceRequired`), y el español fijo (`Flags: fixed`). La
página va antes de las tareas de la traducción, que valen para todos los
idiomas elegidos:

```
Idiomas
Elige los idiomas que Read Aloud lee, traduce y busca en el diccionario.
Puedes agregar o quitar idiomas después en Ajustes > Idiomas.
Idioma principal: Español (el de este asistente; se cambia en Ajustes).

 [x] Español (siempre)          voz 63 MB
 [x] English                    voz 114 MB
 Beta: todavía sin pruebas de calidad
 [ ] Français (beta)            voz 63 MB · traducción 52 MB · diccionario 12 MB
 [ ] Deutsch (beta)             voz 114 MB · traducción 51 MB · diccionario 24 MB
 [ ] Português (beta)           voz 63 MB · traducción 52 MB · diccionario 4 MB
 [ ] Italiano (beta)            voz 64 MB · traducción 53 MB · diccionario 5 MB

 La traducción y el diccionario de cada idioma se bajan solo si sus tareas
 están marcadas (página siguiente).
```

- Los nombres van en su propio idioma, para que cada quien encuentre el suyo.
- La traducción y el diccionario del español y el inglés siguen en sus
  tareas de hoy («Básica», 112 MB; «Diccionario», 15 MB).
- `ExtraDiskSpaceRequired` es fijo por casilla: el espacio que muestra el
  asistente cuenta todo, aunque luego una tarea esté desmarcada. Las cifras
  salen del catálogo al compilar el instalador.
- Lo elegido llega a `setup.ps1` como `-Languages es,en,fr` (una función
  `{code:...}` con `WizardIsComponentSelected`).

### En Ajustes: agregar y quitar idiomas después

Una sección **Idiomas** en Ajustes, con la misma lista:

```
IDIOMAS
 Español                      instalado
 English                      instalado                 [Quitar]
 Français     beta            127 MB                    [Agregar]
 Deutsch      beta            189 MB                    [Agregar]
 Português    beta            119 MB                    [Agregar]
 Italiano     beta            121 MB                    [Agregar]
 Los tamaños incluyen la traducción y el diccionario, si están instalados.
 Las voces y los diccionarios son de otros proyectos. Licencias: ...
```

«Agregar» pide confirmación con el tamaño y las licencias, y corre en segundo
plano `setup.ps1 -AddLanguage fr`, como ya hace «Usar la voz más rápida» con
`-AddVoice`. Al terminar, el idioma aparece en las voces, en la traducción y en
el diccionario. «Quitar» borra sus archivos.

### Decisión: en el instalador y en Ajustes

El borrador recomendaba solo Ajustes. El 30 de noviembre el usuario decidió
tener las dos: la página «Idiomas» del instalador y la sección de Ajustes. Es
práctico: quien ya sabe qué idiomas quiere los elige una vez al instalar, y
quien no, los agrega después. Para que no sea el doble de trabajo:

- **Toda la lógica va en `setup.ps1`** (`-Languages`, `-AddLanguage`,
  `-RemoveLanguage`), con pruebas de Pester. El instalador solo junta lo
  elegido y se lo pasa; Ajustes, lo mismo. El código del instalador (Pascal)
  no tiene pruebas automáticas, así que conviene que haga lo mínimo.
- **Primero Ajustes, después el instalador,** en la misma fase. Ajustes hace
  falta de todos modos (para quitar un idioma, reintentar una descarga que
  falló y para quien ya tiene la 1.5), y el instalador reusa lo mismo.
- **Las casillas beta van desmarcadas** en el instalador: cada una son 120 a
  190 MB más de espera.
- **Los tamaños salen del catálogo** al compilar el instalador: agregar un
  idioma al catálogo no obliga a escribir a mano su casilla.

### Plan de pruebas: la calidad mínima para ofrecer un idioma en beta

**Decisión del usuario (30 nov):** no hay quien hable estos idiomas como
nativo. Por eso se hacen las mismas pruebas que para es-en, que son
automáticas, para garantizar una calidad mínima, y el idioma se queda en beta.
Un idioma que no las pasa no se ofrece.

Lo que en es-en se juzgó de oído (si la voz se entiende y si lee bien las
cifras) se mide aquí con reconocimiento de voz: Whisper large-v3, el mismo de
la [0008](0008-transcripcion.md), transcribe lo que dijo Piper y se compara con
el texto. Eso mide si se entiende, no si suena natural.

Los scripts irían en `pruebas_traduccion\scripts`, fuera del repositorio, como
los de la 0016 y la 0017.

1. **Velocidad de la voz.** `Measure-PiperVoice`
   (`lib/ReadAloud.Voices.ps1`) con dos textos del idioma, uno corto y uno
   largo, en el equipo de referencia y en uno lento (el de la beta.1,
   i3-2375M). El factor es el tiempo de generar entre la duración del audio.
   **Pasa** si la voz por defecto o la rápida tiene un factor de 1.0 o menos
   en el equipo lento (como `$script:RA_SlowVoiceFactor`).
2. **Si la voz se entiende.** 30 frases de FLEURS (Google, CC BY 4.0): son
   las mismas frases en todos los idiomas, leídas por personas. Piper lee las
   30 con cada voz candidata, y Whisper transcribe la voz de Piper y la
   grabación humana. Se calcula el porcentaje de palabras mal reconocidas (la
   tasa de error, WER) de cada una. Whisper reconoce mejor unos idiomas que
   otros, así que lo que cuenta es la relación entre las dos: WER de Piper
   entre WER de la grabación humana. Se calibra igual con `es_MX-claude-high`
   y `en_US-lessac-high`, que ya se aceptaron. **Pasa** si esa relación no es
   más de un 25 % peor que la peor de las dos voces de es y en. Además se
   arma la página de escucha (las candidatas y la grabación humana, en orden al
   azar), para quien hable el idioma y quiera opinar.
3. **Traducción, 30 frases.** 15 escritas en el idioma y 15 en español (los
   10 textos en español de la 0016 y 5 más), con modismos, nombres de código (`config.ejemplo.toml`) y
   cifras, en los dos sentidos. Bergamot en cadena, Hy-MT2 1.8B y 7B. Dos
   jueces automáticos a ciegas con la rúbrica de la 0016 (exactitud, fluidez,
   formato y registro, del 1 al 5).
   **Pasa** si cada motor llega a lo que sacó en es-en (la nota más baja de
   los dos jueces de la 0016, redondeada): Bergamot 2.4, Hy-MT2 1.8B 3.5 y el
   7B 4.3. Las traducciones que invierten el sentido de la frase se cuentan
   aparte.
4. **Diccionario.** Cobertura con unas 2 500 palabras de textos reales del
   idioma (artículos de Wikipedia y documentación), como en la 0017: qué
   parte de las palabras tiene traducción en WikDict y cuál tiene definición.
   Y 30 frases del idioma con palabras de varios sentidos, como las 32 de la
   0017. **Pasa** con un 85 % de las palabras distintas con traducción y un
   75 % de aciertos en la frase (es-en: 90.5 % y 81 %).
5. **Detección.** 50 frases del idioma, 50 en español y 50 mezcladas (el
   idioma con términos en inglés), con todos los idiomas del paquete
   activos. **Pasa** con un 95 % de aciertos en las frases de 5 palabras o
   más, y si ninguna frase corta cambia la voz.
6. **Cifras, unidades y siglas.** 20 frases con fechas, horas, porcentajes,
   unidades (MB, GB, ms), siglas y rutas, pasadas por la normalización del
   idioma y leídas con la voz elegida. Whisper las transcribe y se comprueba
   cada cifra y cada unidad (las cifras se comparan como números, escritas
   con dígitos o con palabras). **Pasa** con el 90 % bien dichas, y se
   comparan con las mismas 20 frases en español.

Los resultados van a este ADR (o a uno nuevo por idioma) y a
`docs/idiomas.md`. Un idioma que pasa todo se ofrece con `Estado = 'beta'`.
Pasa a `'estable'` solo si alguien que lo hable revisa la página de escucha y
las frases del punto 6, por ejemplo una persona que lo pida en GitHub.

### Los primeros idiomas

Recomiendo cuatro, en este orden: **francés, alemán, portugués e italiano.**

- Tienen todo en todas las capas, con licencias libres: voz de Piper que
  funciona con el piper.exe actual (si se fija la revisión), Bergamot
  `base-memory` en los dos sentidos con notas de Mozilla iguales o mejores que
  las de es-en (0.865 a 0.889, frente a 0.854 y 0.857), Hy-MT2 sin descarga
  nueva y WikDict con el español y el inglés.
- De los idiomas con todo y alfabeto latino, son los únicos que también lee
  Qwen3-TTS (el neerlandés, el polaco, el checo, el turco y el indonesio no):
  la voz propia se podría probar en ellos más adelante.
- Usan el alfabeto latino y la misma puntuación: el corte de frases (con sus
  abreviaturas) y la búsqueda de palabras del diccionario sirven como están.
- **El francés primero,** como prueba de todo el sistema: tiene el WikDict
  fr-es más grande después del alemán, tres voces medium con licencia
  CC BY o CC BY-SA, y es fácil de separar del español.
- **El alemán después:** su voz *high* (CC0) funciona hoy sin cambiar nada y
  tiene el diccionario más grande.
- **Portugués e italiano al final,** porque se parecen mucho al español: son
  la prueba difícil de la detección, y sus WikDict con el español son chicos
  (0.26 y 0.30 MB). Para el italiano, la voz buena (*serena*) llegará solo con
  el motor nuevo de Piper.
- Neerlandés y polaco tienen todo y podrían ser los siguientes. El catalán no
  tiene Hy-MT2 y es el más difícil de separar del español. El ruso tiene todo
  y se detecta fácil por su alfabeto; va detrás de los de alfabeto latino, que
  aprovechan más de lo que ya hay. Chino y japonés, más adelante (ver arriba).

## Alternativas

- **Ofrecer todos los idiomas de Piper (58).** 37 de ellos no tienen WikDict
  con el español o Bergamot en los dos sentidos, y ninguno tiene pruebas.
- **Pasar a `libpiper` de piper1-gpl ya.** Abriría las voces reentrenadas, la
  *serena* italiana, el chino y el japonés. Pero no hay ejecutable para
  Windows (habría que compilarlo en CI y firmarlo), es GPLv3 y cambia el motor
  de todas las voces. Merece su propio ADR, con su prueba de escucha.
- **Un detector estadístico** (fastText `lid.176`, CLD2): más preciso con
  muchos idiomas, pero es código nativo nuevo en el nivel básico. Se retoma si
  la prueba 5 falla.
- **Definiciones de Open Multilingual Wordnet:** casi solo sinónimos, cada una
  con su licencia y en XML.
- **Un tercer traductor (OPUS-MT o Argos) para los pares directos con el
  español:** otro motor, con Python, solo para quitar el paso por el inglés.
  Primero se mide cuánto se pierde en la cadena (prueba 3).

## Consecuencias

- Toca casi todos los archivos del lector (unas 170 líneas en 13 archivos):
  sería la 1.6.0.
- Cada idioma son 120 a 190 MB de descarga en el nivel básico. El nivel alto
  no agrega nada.
- Los idiomas nuevos se ofrecen en beta, con una calidad mínima medida sin
  oídos nativos: que se entienda y que traduzca como es-en, no que suene
  natural.
- La interfaz sigue en español e inglés; el idioma principal puede ser otro.
- Más atribuciones en NOTICE, en «Acerca de» y en la ventana del diccionario:
  CC BY y CC BY-SA piden citar a los autores de cada voz y de cada WikDict.
- Fijar la revisión de las voces evita sorpresas como la de noviembre, pero
  congela las voces: actualizarlas es un cambio a propósito, con su prueba.
- Este ADR enlaza a la 0017, que está en la rama `v1.5.0`: el enlace funciona
  cuando esa rama llegue a `main`.

## Decisiones del usuario (30 nov)

1. **Dónde se eligen los idiomas:** en el instalador y en Ajustes, con la
   misma lógica en `setup.ps1` (ver «Decisión: en el instalador y en Ajustes»).
2. **Calidad:** no hay quien hable estos idiomas como nativo. Se hacen las
   pruebas automáticas de es-en como calidad mínima, y los idiomas se quedan
   en beta (ver el plan de pruebas).
3. **Idioma principal:** el que se elige al empezar el instalador, y se cambia
   en Ajustes. Con la opción B: un ajuste propio, `MainLanguage`, que por
   defecto sigue al de la aplicación (ver «El idioma principal»).
4. **Las voces de Piper:** el arreglo (revisión fija y sha256) lo hace la
   sesión de la 1.5.0, antes de publicarla.

## Preguntas abiertas

Ninguna por ahora. Lo que falta saber sale de las pruebas de cada idioma.

## Implementación (1.6.0, 30 de noviembre a 14 de diciembre de 2026)

Se hizo como está arriba, con estas diferencias:

- **Solo el francés.** Alemán, portugués e italiano quedan para después.
- **Voces:** el catálogo usa una versión fija del repositorio de voces de
  Piper, porque las voces reentrenadas después no cargan en el motor que se
  instala.
- **Instalador:** las casillas tienen sus tamaños escritos en
  `instalador/read_aloud.iss` y una prueba falla si no coinciden con el
  catálogo (no se generan al compilar). Al actualizar, la página de idiomas no
  se muestra, para no deshacer lo que se cambió en Ajustes.
- **Ajustes:** el segundo idioma solo aparece con un tercer idioma instalado.
- **Diccionario:** los WikDict del francés se bajan del release
  `datos-diccionario-2026-12`. El índice español-francés se arma en el equipo.

### Lo medido del francés (14 de diciembre)

| Prueba | Resultado | Mínimo | Estado |
|---|---|---|---|
| 1. Velocidad de la voz | factor 0.05 (como `es_MX-claude-high`) | 1.0 en el equipo lento | Falta el equipo lento |
| 2. Si la voz se entiende | relación con la persona: básica 1,07; alta calidad 0,34; entrenada 0,69; desde una grabación 0,48 | hasta 1,75 | Pasa |
| 3. Traducción | Bergamot 2,83; 1.8B 3,61; 7B 4,50 | Bergamot 2.4; 1.8B 3.5; 7B 4.3 | Pasa |
| 4. Diccionario, 30 frases | 27 de 30 (90 %) | 75 % | Pasa |
| 4. Diccionario, cobertura | 85,6 % de las palabras distintas (89,6 % sin nombres propios; 92,2 % del texto) | 85 % | Pasa |
| 5. Detección | 137 de 138 (99,3 %); 0 cambios de voz por frases cortas | 95 % | Pasa |
| 6. Cifras, unidades y siglas | de 60: básica 55 (91,7 %); Qwen3-TTS 59 (98,3 %) | 90 % | Pasa |

**Prueba 2.** 30 frases de FLEURS dev que están en francés, español e inglés,
transcritas con Whisper large-v3. Tasa de error (palabras mal reconocidas) de
la persona: es 2,0 %, en 3,8 %, fr 4,0 %; de las voces francesas: Piper
(`fr_FR-siwis-medium`) 4,2 %, entrenada 2,7 %, alta calidad 1,4 %, creada
desde una grabación 1,9 %. El límite, 1,75, es la peor voz ya aceptada
(`es_MX-claude-high`, 1,40) más un 25 %. Las voces de Qwen3-TTS generan en una
tarjeta de 8 GB con factor 0,24 a 0,28, sin repeticiones ni errores.

**Prueba 3.** Los dos jueces son de IA (Claude), a ciegas y por separado; nadie
que hable francés lo ha revisado. Medias de español a francés y de francés a
español: Bergamot 2,51 y 3,16; 1.8B 3,22 y 4,00; 7B 4,43 y 4,58. Traducciones
que invierten el sentido, de 30: Bergamot 1, 1.8B 1, 7B 0. El 1.8B pasa por el
promedio, pero de español a francés no llegaría a 3,5.

**Prueba 6.** Las frases pasan antes por la normalización, como al leer. La
primera medida dejó la voz básica en 86,7 % y mostró errores que cambiaban el
sentido, ya corregidos y vueltos a medir:

- El signo menos no se decía en español ni en francés («-4 °C» sonaba «4
  grados»).
- «n° 24» y «M. Dupont» sonaban mal en francés con la voz básica.
- Las voces de Qwen3-TTS leían «850,00 €» como «850 mil» en español, y a veces
  el euro como «dólares».

En francés quedan «1/3» (suena «un tres») y, con la voz básica, «miles», una
sigla y un año. En las mismas 20 frases en español, la voz básica queda en 95 %
y las de Qwen3-TTS entre 91,7 y 95 %; fallan «n.º» y «1/3» y, con Qwen3-TTS,
«°C», «kg» y «3.er». Las 20 frases no traen rutas de archivo, que el plan
nombraba.

La cobertura se midió con las 137 frases de FLEURS fr_fr dev (3100 palabras,
de Wikinews, Wikijunior y Wikivoyage), después de darle al diccionario las
formas de las palabras gramaticales («cette», «aux», «telle»). Faltan sobre
todo «ne», los posesivos («sa», «notre») y «plupart», que WikDict no trae.

Las frases de las pruebas 4 y 5 las escribió quien hizo la implementación, no
son de textos reales. La detección empezó en 94,9 % y se ajustaron las listas
del francés con esas mismas frases; en otras 40 que no se usaron para ajustar
pasó de 92,3 % a 97,4 %. Los tres fallos del diccionario: dos por una mala
traducción de la frase (Bergamot) y uno porque WikDict no trae «prohibir» para
«défendre».

## Cambios tras revisarlo con el usuario (14 de diciembre de 2026)

- **«Demo» y no «beta».** Nadie que hable francés lo ha revisado: la interfaz
  y la documentación lo llaman demo hasta que alguien lo haga.
- **Voces por calidad, por idioma.** Los ajustes muestran en cada idioma la
  voz básica (Piper), la de alta calidad y las propias, con un botón visible
  para agregar idiomas y otro para renombrar la voz. El motor deja de ser un
  ajuste global: sale de la voz elegida.
- **La voz de alta calidad** es Qwen3-TTS base sin entrenar: se le da el
  vector de timbre (x-vector) de una muestra que genera la voz de Piper del
  idioma, así que no hace falta grabar a nadie ni bajar nada.
- **CustomVoice, opcional.** Si está bajado Qwen3-TTS CustomVoice (voces ya
  hechas, 4,5 GB; la app no lo baja), la muestra la dicen sus voces Serena y
  Ryan y cada idioma tiene dos voces de alta calidad. Solo se usa para grabar
  la muestra: se lee con el modelo base, porque en la tarjeta cabe uno.

## Alemán, portugués e italiano (demo, 15 de diciembre de 2026)

Se agregaron igual que el francés, como demo: nadie que hable esos idiomas los
ha revisado. Medido con 100 frases de FLEURS (Bergamot, 1.8B y 7B) y 30 frases
con la voz, transcritas con Whisper large-v3.

- **Traducción (chrF).** Hacia el inglés, los tres idiomas quedan al nivel de
  español a inglés (59.6 a 62.2 con los tres motores): alemán 68.0 a 71.6,
  portugués 70.2 a 73.0, italiano 62.3 a 64.6. Hacia el español quedan 3 a 4
  puntos bajo inglés a español (56.1 a 57.1): alemán 52.4 a 53.7, portugués
  53.3 a 54.3, italiano 51.5 a 52.1. El 7B es el mejor, o está empatado, en
  casi todos los pares.
- **Traducción, prueba 3 con dos jueces de IA (Claude), a ciegas y por
  separado:** 60 frases de FLEURS (10 por sentido y por idioma), tres
  candidatos por frase en orden al azar, notas de 1 a 5 en exactitud, fluidez,
  formato y registro. Nadie que hable esos idiomas lo ha revisado. Medias
  (mínimos: Bergamot 2.4, 1.8B 3.5, 7B 4.3): Bergamot 3.88, 1.8B 4.26, 7B
  4.74; todos pasan, y también en cada sentido por separado (el más bajo de
  cada motor: Bergamot 3.39 de español a alemán, 1.8B 3.94 de español a
  alemán y de alemán a español, 7B 4.65 de portugués a español). Los dos
  jueces difieren 0.17 puntos de media y eligen el mismo mejor en 53 de 60
  frases. El 7B es el mejor en 84 de 120 votos, el 1.8B en 21 y Bergamot en
  15; errores críticos que anotaron: Bergamot 54, 1.8B 42, 7B 12. Los
  sentidos hacia el español son los más parejos (4.38 a 4.85); de español a
  alemán, portugués e italiano, Bergamot es lo más flojo (3.39 a 3.84). Las
  frases son de noticias y viajes, más fáciles que los textos técnicos del
  francés, así que las medias no se comparan con las de esa prueba.
- **Voz, tasa de error de palabras frente a la persona** (límite 1.75):
  alemán, Piper alta 1.17 y media 0.96; Qwen3-TTS 0.58 y 0.71. Portugués, Piper
  0.85; Qwen3-TTS 0.54 y 0.69. Italiano, Piper (`it_IT-paola-medium`) **2.47, no
  pasa**; Qwen3-TTS 0.40 y 0.47. Los fallos de Piper en italiano son palabras
  difíciles y nombres propios (Las Cañitas, bhajan), pero también palabras
  comunes («molteplici» sonó «molte attrici»). Con 30 frases la diferencia no
  es pequeña, pero sí poca muestra. No hay otra voz de Piper en italiano que
  no sea de calidad baja.
- **Velocidad de Piper, en el equipo de desarrollo:** factor 0.067 a 0.070 en
  las voces medias; alemán alta 0.266. Falta el equipo lento.
- **Diccionario.** Las palabras que no están en el par se buscan pasando por
  el inglés. Cobertura del texto: alemán a español 87.3 %, portugués a español
  82.8 % (antes 44.4 %), italiano a español 84.4 % (antes 45.8 %); español a
  alemán, portugués e italiano, 73.7 a 76.6 %.
- **Marca exacta de frases.** En 100 frases, cada frase con varias cláusulas
  recibe marca con los tres motores; quedan representadas todas las cláusulas
  en el 97 a 100 % (Bergamot), 82 a 94 % (1.8B) y 85 a 94 % (7B).
