# Languages and pronunciation

[User guide](guide.md) · [Settings](settings.md) · [Translation](translation.md) · [Troubleshooting](troubleshooting.md) · [Español](idiomas.md)

## More languages (demo)

Yomika-Voice comes with Spanish and English. You can add four more, as a
**demo**: no speaker has reviewed their quality, only automated tests and AI
judges.

| Language | Code | Basic voice (Piper) | Download |
|---|---|---|---|
| French | `fr` | `fr_FR-siwis-medium` | 127 MB (voice 63, translation 52, dictionary 12) |
| German | `de` | `de_DE-thorsten-high` | 189 MB (114, 51 and 24) |
| Portuguese | `pt` | `pt_BR-faber-medium`, from Brazil | 119 MB (63, 51 and 4) |
| Italian | `it` | None (see below) | 121 MB (64, 53 and 5) |

The translation and the dictionary are downloaded only if you already have them
for Spanish and English. Add and remove languages like this:

| Where | How |
|---|---|
| When installing | The **Languages** page of the installer (new installations only) |
| Later | Settings, **Languages and voices**: **Add a language** or **Remove** |
| In the console | `.\setup.ps1 -AddLanguage fr` and `.\setup.ps1 -RemoveLanguage fr` (or `de`, `pt`, `it`) |

With a language added:

- **Reading:** its sentences are detected and read with its voice, and units,
  amounts and abbreviations are said in words of that language.
- **Translation:** between the main language and the second one (Settings).
  Between two languages other than English, the basic translator goes through
  English, so it loses a little more. Hy-MT2 translates directly.
- **Dictionary:** WikDict translations, through English if the word is missing in
  that pair. The definitions are those of the English word (WordNet). Spanish has
  its own, from Wiktionary.

> **Italian** is read only with the high-quality voice, which needs an 8 GB
> NVIDIA card. The basic Piper voice made 2.47 times the errors of a person in
> the test (the limit is 1.75), so it is not offered and Italian is not detected
> until you choose the high-quality one in Settings. The Piper voice
> (`it_IT-paola-medium`) is installed anyway, because the high-quality voice is
> prepared from its sample. Without that card, Italian is not read aloud.

Measured with the other voices (word errors compared with a person reading the
same sentences; less is better and 1 equals the person):

| Language | Basic voice | High quality |
|---|---|---|
| French | 1.05 | 0.35 |
| German | 1.17 (the light one, 0.96) | 0.58 and 0.71 |
| Portuguese | 0.85 | 0.54 and 0.69 |
| Italian | 2.47 | 0.40 and 0.47 |

The design and the measurements are in
[ADR 0018](adr/0018-paquetes-de-idiomas.md) (in Spanish).

## The voices of each language

In Settings, **Languages and voices**, each installed language shows its voices
in three groups:

| Group | What it is | What it needs |
|---|---|---|
| **Basic** | A Piper voice or, in Spanish and English, Kokoro | Any computer; Kokoro, 8 GB of RAM |
| **High quality** | Untrained Qwen3-TTS: with a timbre similar to the Piper voice of the language or, if CustomVoice is downloaded, with its voices Serena and Ryan | An 8 GB NVIDIA card and Qwen3-TTS installed ([guide in Spanish](voz-personalizada.md)) |
| **Your voices** | The ones you import, create or train | The same, except imported Piper voices |

The high-quality voice is prepared once per language, with **Set up the
high-quality voice** or `.\setup.ps1 -AddQwenVoice fr`. It downloads nothing and
uses the card for a few minutes.

Qwen3-TTS CustomVoice is optional and the app does not download it (4.5 GB,
Apache-2.0). If it is in the voice's model cache, each language has two
high-quality voices, Serena and Ryan. Neither is a native speaker of Spanish or
of the demo languages.

The marked voice is the one that reads. You can rename it; leave the name empty
to go back to the original. If the card or the voice is missing, the basic voice
reads that language and Settings says why.

### Your own voices, or ones you downloaded

Below the list, **More voices** has two buttons. Settings downloads nothing here:
you choose files you already have.

**Add a voice from a file** accepts:

| What you choose | What it needs | How it is checked |
|---|---|---|
| The `.onnx` of a Piper voice | Its `.onnx.json` next to it, and the language installed | It says a sentence; if it does not play, it is not added |
| The `ajuste.json` of a Qwen3-TTS voice | `voz.safetensors` (and `lora.safetensors` if trained) in the same folder; the base model on this computer | The files are checked and the voice reads a test sentence; if it cannot, it is not added. It takes about a minute |

If the folder of a Qwen3-TTS voice has a `paquete.json`, as exported voices do, its
format version and the SHA-256 of every file are checked before copying anything.

**Create a voice from a recording** imitates the timbre of a 10 to 30 second
recording (WAV, FLAC, MP3 or OGG), without training. To also copy your way of
speaking, train it. You can use the Yomika-Voice model (Qwen3-TTS 1.7B Base) or
another one you downloaded, by choosing the `config.json` in its folder. It must
be a Qwen3-TTS **Base** model with `.safetensors` weights; only the 1.7B is
tested. Only one base model fits on the card at a time: the one of the voice of
your main language wins, and voices made with another are read by the basic voice.

| | Piper | Kokoro | Qwen3-TTS |
|---|---|---|---|
| Add a downloaded voice | Yes | No | Yes |
| Create one from a recording | No | No | Yes |
| Train one with the guide | No | No | Yes |
| Read a paragraph in one go, with an even tone between sentences | No | No | Yes, in Spanish and English |

With Kokoro, Yomika-Voice uses one voice for Spanish (Dora) and another for
English (Heart). Each sentence is generated separately, but its tone changes
little from one to the next (0.38 semitones on average,
[ADR 0020](adr/0020-voz-kokoro-sin-tarjeta.md)). Voices from other programs, such
as XTTS or RVC, do not work.

Reading by paragraphs works with any Qwen3-TTS voice, including the ones you add,
create or train ([ADR 0021](adr/0021-lectura-por-bloques.md)). It has only been
measured with one voice. French, German, Italian and Portuguese are still read
sentence by sentence.

Only data files are accepted (`.onnx`, `.json`, `.safetensors`): PyTorch `.pt`
and `.bin` files can run code when opened. Use only your own voice or one you
have permission to use. From the console:

```powershell
.\setup.ps1 -ImportVoice <path to the .onnx or ajuste.json>
```

```powershell
.\setup.ps1 -NewVoice en -Recording <audio> -VoiceTitle "My voice" [-BaseModel <folder>]
```

## How it decides the language

Each sentence gets a score for each installed language, and the highest wins if
it leads the second by enough. Scores are divided by the number of words, which
makes a six-word sentence comparable to a sixty-word paragraph.

Three kinds of evidence count:

- **Function words.** Lists of words that clearly belong to one language. The
  ambiguous ones are left out on purpose: `a`, `no`, `me` or `son` exist in both
  Spanish and English.
- **Spelling.** The letters of each language: accents, `ñ` and opening marks for
  Spanish; `ç`, `è` or `œ` for French; `ß` for German; `ã` or `õ` for Portuguese.
- **Endings.** `ción`, `mente` or `ando` for Spanish; `ing`, `tion` or `ness` for
  English; `eau`, `eur` or `aient` for French.

The lists are in `config/idiomas/`.

To change the language being read, a sentence needs at least five words and a
clear language. A short or ambiguous one inherits the language of the previous
sentence, so an `OK, perfect` in the middle of a paragraph does not make the
voice jump.

You can see the whole decision without listening:

```powershell
.\read_aloud.ps1 -ShowPlan
```

It shows the text already split, with the language of each part and the scores of
the whole text. To force the language:

```powershell
.\read_aloud.ps1 -Language English
.\read_aloud.ps1 -Language Spanish
.\read_aloud.ps1 -Language fr          # the code of an added language
```

With a forced language everything is read with a single voice.

## The pronunciation dictionary

`config/terms_es.tsv` rewrites English terms with Spanish spelling before passing
them to the Spanish voice. It is a text file with one term per line, separated by
a tab:

```
deploy	diplói
pull request	pul rikuést
cache	caché
API	a pe i
```

### Your own dictionary, from Settings

You do not need to edit that file. In Settings, **Pronunciation** shows the whole
dictionary, with a search box. Choose the **language of the text** (Spanish or
English) and the **voice** (Piper or your own); then choose a word, see how it is
said, change it, test it and save it. It applies from the next reading. **Remove
mine** goes back to the factory version, or deletes the word if it was only yours.

Your changes are kept in `read_aloud_piper/runtime/terminos_usuario_es.tsv` and
`terminos_usuario_en.tsv`, which updates do not touch, and they win over
`config/terms_es.tsv` and `config/terms_en.tsv`. The English one is for acronyms
and names the English voice says badly (`kubectl`, `nginx`...), and applies only
to what the English voice reads.

### A different spelling for your own voice

Your own voice (Qwen) does not pronounce like Piper. An optional third column is
the spelling for it; without it, both use the second one:

```
GitHub	Guit jab	Guit jap
```

Rules of the file:

- Separate with **a tab**, not spaces.
- Capital letters do not matter.
- Lines that start with `#` are comments.
- Save it as UTF-8, because accents mark the stress.
- Terms of several words win over single ones, so `pull request` applies before
  `pull`.

### How to add a term

Listen first to how it sounds:

```powershell
.\read_aloud.ps1 -InputText "vamos a revisar el rollout"
```

If you do not like it, add the line to the file and restart Yomika-Voice (tray
icon menu). To write the pronunciation for the Spanish voice, think how you would
say it in Spanish and write it with Spanish letters:

| English sound | Write it as | Example |
|---|---|---|
| `sh` | `ch` | `push` → `puch` |
| `j`, soft `g` | `y` | `job` → `yob` |
| `w` | `u` | `workflow` → `uérkflou` |
| `th` | `t` | `throughput` → `trúput` |
| Aspirated `h` | `j` | `hardware` → `járduer` |
| Initial `s` + consonant | `es` | `string` → `estrín` |

Put the accent mark where the stress falls in English. Without it, Spanish
applies its own rules and `deploy` sounds like `DÍploi` instead of `diplói`.

### If a term is not wanted

Delete it. The file does not need to be complete, and one rule too many is more
annoying than one missing.

## When the dictionary and when the English voice

The dictionary is for single words inside a Spanish sentence. The English voice
comes in when there are whole sentences in English. The split is intentional:
changing the voice in the middle of a sentence is more annoying than an
approximate accent, while reading a whole English paragraph with a Spanish voice
is exactly the problem to solve.

## Changing the voice

See the ones you have installed:

```powershell
.\read_aloud.ps1 -ListVoices
```

`setup.ps1` knows these (the list, with checksums and licenses, is in
`config/idiomas.psd1`) and downloads them if you put them in the settings:

| Voice | Language |
|---|---|
| `es_MX-claude-high` | Mexican Spanish, high quality |
| `es_MX-ald-medium` | Mexican Spanish, lighter |
| `es_ES-davefx-medium` | Spanish from Spain |
| `en_US-lessac-high` | US English, high quality (the one installed) |
| `en_US-lessac-medium` | The same voice, lighter |
| `en_US-amy-medium` | US English |
| `en_GB-alba-medium` | British English |
| `fr_FR-siwis-medium` | French from France (demo; `setup.ps1 -AddLanguage fr`) |
| `de_DE-thorsten-high` | German, high quality (demo; `setup.ps1 -AddLanguage de`) |
| `de_DE-thorsten-medium` | The same voice, lighter |
| `pt_BR-faber-medium` | Brazilian Portuguese (demo; `setup.ps1 -AddLanguage pt`) |
| `it_IT-paola-medium` | Italian: installed only to prepare the high-quality voice |

Choose the voice in Settings, Languages and voices, or change `Voices` in
`config/settings.local.psd1` (for example
`Voices = @{ en = 'en_GB-alba-medium' }`), run `setup.ps1` and restart
Yomika-Voice.

`setup.ps1` downloads them from a fixed version of the voice repository (2
November 2026) and checks the SHA-256 of both files. Since 9 November that
repository has retrained many medium voices with two-letter phonemes, which the
installed engine (Piper 2023.11.14-2) cannot load. If you download a voice by
hand, take that version or an earlier one.

### On a slow computer

`setup.ps1` measures each voice when it installs it: how long it takes to generate
its audio compared with how long the audio lasts. If a high-quality voice takes
longer than its audio, reading would wait between sentences, so it installs the
lighter one of that language, measures it and, if it really is faster, selects it.
The other one stays installed. It does not do this if you already chose the voice:
then Settings, Languages and voices, tells you, with the button **Use the faster
voice** (about 60 MB if it is missing). The measurements are in
`read_aloud_piper\runtime\voces_equipo.json`, and **Measure this computer**
repeats them. On a low-end test computer (an i3-2375M without AVX2),
`en_US-lessac-high` took 4 to 8 times the length of its audio; on a normal one,
less than 0.2.

There are many more in
[rhasspy/piper-voices](https://huggingface.co/rhasspy/piper-voices). To use one
that is not in the list, download the `.onnx` and its `.onnx.json` and add it with
**Add a voice from a file**.
