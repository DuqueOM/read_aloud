# Read Aloud

[![CI](https://github.com/DuqueOM/read_aloud/actions/workflows/ci.yml/badge.svg)](https://github.com/DuqueOM/read_aloud/actions/workflows/ci.yml)

English · [Español](README.es.md)

<p align="center">
  <img src="docs/media/demo.gif" width="800" alt="The demo text is selected and read aloud, with each sentence and word highlighted in the text panel; then an English text is translated and read in Spanish, with the original below">
</p>

With sound: the technical terms in Spanish and the switch to the English voice
and back ([download the full 55-second video](docs/media/demo.mp4), with the
translation).

https://github.com/user-attachments/assets/59986ab1-2789-42c1-a016-11651bd9fa13

Reads the selected text aloud with a keyboard shortcut, using neural voices
that run on your own machine. Once the voices are installed, you can read
offline without an account. Installation and update checks use the internet.
[Privacy and connections](docs/privacy.md).

It is built for reading while you work: it tells Spanish from English within
the same text and pronounces technical terms the way you would say them, not
the way a reader that knows no English would.

```
Ctrl+Alt+V          read the selected text (no need to copy it first)
Ctrl+Alt+X          stop
Ctrl+Alt+P          pause or resume
Ctrl+Alt+,          back 10 seconds
Ctrl+Alt+.          forward 10 seconds
Ctrl+Alt+R and L    faster or slower
Ctrl+Alt+T          translate the selected text and read the translation
```

Everything, step by step and without technical terms, is in the
[user guide](docs/guia.md) (in Spanish; also in Settings, About, and in the
tray icon's menu).

On Spanish keyboards Ctrl+Alt is the same as AltGr, so the defaults avoid the
keys that type something with AltGr (Ctrl+Alt+Q would take away the @ on a
Latin American keyboard). If you choose one of those, Read Aloud does not
enable it and tells you why.

Read Aloud keeps an icon in the system tray, next to the clock: it shows that
it is running, opens the settings, and "Quit Read Aloud" closes it
completely. Every shortcut can be changed from the settings (click it and press
the new combination).

While it reads, a small bar stays on top of all windows, with pause, skip,
speed and position. It closes on its own when the reading ends.

![The floating bar while reading](docs/media/player.png)

The `≡` button on that bar opens the text being read, with the current
sentence highlighted and what was already read dimmed, so you don't lose your
place when you switch windows. Clicking a sentence jumps to it, and the text
can be selected and copied with a right click. The window can be widened or
narrowed from its left and right sides: when it is narrow, the buttons move to a
second row and, at the narrowest, the least used ones go into a `...` menu. With
the text open it can also be resized from the top, the bottom and the corners.
It moves with the tab on top, and the width you choose is remembered.

![The text panel: the current sentence highlighted and what was read dimmed](docs/media/panel.png)

`Ctrl+Alt+T` translates the selected text from English to Spanish or the other
way around (or between the languages you add), also offline, and reads it with
the voice of the other language.
The panel shows each translated sentence in large type with its original in
small type right below, highlighted together, and fills up while it
translates: the first sentence plays right away. There are two levels, a basic
one for any computer and a high one with a language model, and a subtitles mode
that reads the original with the translation under each sentence; the player
switches it without losing your place. The word being spoken is highlighted
inside its sentence. See
[docs/traduccion.md](docs/traduccion.md) (in Spanish).

![The panel with a translation: the Spanish text in large type and the English original below](docs/media/traduccion.png)

The gear button (or the desktop shortcut the installer can create) opens the
settings, grouped by category and with search. Everything applies at once,
with no restart: language, theme and accent color, opacity, size and font; the
installed languages and the voice of each one, including your own; pauses;
translation; the keyboard shortcuts; and a pronunciation dictionary where you
can search every word, change how it is said for each language and each voice,
and test it. "Downloads and repair" downloads, removes or repairs each item on
its own: voices, translators and dictionary. See
[docs/configuracion.md](docs/configuracion.md#panel-de-ajustes) (in Spanish).

<p align="center">
  <img src="docs/media/ajustes.png" width="31%" alt="The settings panel: language, theme, color, size and text panel">
  <img src="docs/media/ajustes_idiomas.png" width="31%" alt="The settings panel: languages and voices">
  <img src="docs/media/ajustes_descargas.png" width="31%" alt="The settings panel: downloads and repair">
</p>


The detailed documentation in [docs/](docs/) is in Spanish.

## What's inside

- **A resident process instead of a script per shortcut.** The shortcut does
  not start PowerShell: it writes to a named pipe of a process that keeps one
  `piper.exe` per language with its model already loaded. The command is
  accepted in 20 to 80 ms and the first sentence is synthesized in 60 to
  200 ms; before, starting PowerShell alone took 400 to 800 ms, and the model
  was reloaded for every chunk.
- **Sentence-by-sentence streaming.** Each chunk is one sentence: the first
  one plays as soon as it is ready while the next ones are generated, and the
  panel highlights exactly what you hear.
- **Structure-aware pauses.** Before splitting, the text is read as what it
  is (headings, paragraphs, table rows, bullets), and each kind of block gets
  its own pause.
- **Language per sentence, words by dictionary.** Each sentence picks its
  language with stop words, spelling and morphology, normalized by length so
  a short sentence can be compared with a long paragraph. A single English
  word does not switch the voice: a dictionary of 250 terms rewrites it with
  Spanish spelling.
- **Local translation in two levels.** Mozilla's Bergamot on any computer and,
  when it fits, Tencent's Hy-MT2 with llama.cpp, chosen for each translation
  from the free graphics card memory and RAM. With a language model the first
  sentence is translated on its own and plays while the rest is translated.
  Quality was measured with two blind judges on 20 texts, and the time to the
  first sound and the voice slowdown for each combination
  ([ADR 0016](docs/adr/0016-traduccion-local.md)). Each sentence keeps its
  pair right below (the language model still translates the whole paragraph,
  for the context); in subtitles mode it reads the original with the voice of
  its language and the translation goes below, highlighted at the same time.
- **A dictionary in the text panel, offline.** Ctrl+click a word: its
  pronunciation, the translation that fits its sentence, the definition and
  the other meanings with examples, with "Listen" and "Save" (a CSV file for Anki). Open
  English WordNet, the Spanish Wiktionary and WikDict, about 22 MB
  ([ADR 0017](docs/adr/0017-diccionario-en-el-panel.md)).
- **Made to fit the computer.** The installer measures how fast each voice
  speaks on that computer and uses a lighter one if the high-quality voice
  would make the reading wait, and shows its progress without a console
  window. Everything is downloaded from fixed versions and checked with
  SHA-256.
- **Nothing is generated twice.** The audio of each sentence and each
  translation are kept for a few minutes: reading a text again, or part of it,
  copies the audio instead of generating it again.
- **More languages, as packs.** French, German, Portuguese and Italian come
  with their voice, detection, translation and dictionary. Each one is a data
  file, not code, and has to pass tests whose limits were set before measuring:
  the basic Italian voice did not pass them and is not offered
  ([ADR 0018](docs/adr/0018-paquetes-de-idiomas.md)).
- **Three kinds of voice per language.** Basic on any computer: Piper
  and, where the computer runs it comfortably, Kokoro, more natural in Spanish
  and English and without a graphics card; high
  quality (untrained Qwen3-TTS) on an 8 GB card; and your own: from a file, from
  a 10 to 30 second recording, or trained.
- **An optional custom voice.** A pipeline that extracts one speaker from
  recordings where several people talk, cleans and transcribes the audio and
  fine-tunes [Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS) with LoRA,
  fixing three bugs in the official recipe. To read in real time on an 8 GB
  card, the LoRA layers are merged into the weights, the 15 steps of the
  small code predictor are replayed as a CUDA graph and sentences are
  generated in batches. Generation goes from 3.76 to 0.34 times the audio
  length, with predictions checked against the library.
- **Decisions on record.** Each important choice is an
  [ADR](docs/adr/README.md) with its measurements and the alternatives that
  were discarded.

## Requirements

| Requirement | Details |
|---|---|
| Windows | 10 or 11, 64-bit |
| Windows PowerShell | 5.1, the one that comes with Windows |
| Disk space | About 210 MB for the engine and two voices, 112 MB for the basic translation and 50 MB for the dictionary. Each extra language, 120 to 190 MB |
| 12 GB of RAM and a processor with AVX2 | Only for the better quality translation (1.17 GB), which is optional |
| NVIDIA GPU, 8 GB | Only for the high-quality and custom voices and the big translation model; all optional |

No administrator rights are needed. Nothing is installed outside the
repository folder and your Startup folder.

## Installation

**The easy way (no programming knowledge needed).** Download
`ReadAloud-Setup-<version>.exe` from the
[latest release](https://github.com/DuqueOM/read_aloud/releases/latest), open
it and follow the wizard. It installs for your user only (no administrator
rights), downloads the voices (about 200 MB, once) and, if you leave the box
checked, starts Read Aloud when you sign in. Then select any text and press
`Ctrl+Alt+V`.

The installer is not code-signed (a certificate costs money every year), so
the first time Windows SmartScreen may say "Windows protected your PC": click
"More info" and then "Run anyway". Next to the installer there is a `.sha256`
file with its checksum, so you can check that the download is intact:

```powershell
(Get-FileHash .\ReadAloud-Setup-1.2.0.exe).Hash
```

The installer can put a shortcut on the desktop that opens the settings (no
reading needed), and the Start menu gets "Read Aloud settings", "Close Read
Aloud", "Install or repair the voices" and "Uninstall Read Aloud" (also in
"Apps" in Windows Settings; it asks whether to keep your settings and
dictionary).

The installer downloads the voice engine and the voices (about 200 MB). If
that fails (no internet, a firewall or an antivirus in the way), it tells you,
and Read Aloud offers to download them the first time you open it; you can
also use "Install or repair the voices" in the Start menu. What happened is
written in `read_aloud_piper\runtime\setup.log` (the first thing to send if you
ask for help).

On the tasks page you choose the translation, with the size and license of each
part: the basic one (112 MB) comes checked; the better quality one (1.17 GB),
checked if your computer can use it, or unchecked with the reason; and the big
model for the graphics card (4.6 GB), offered if you have an NVIDIA card with
8 GB or more. Everything is checked with sha256 before it is installed. If the
translation fails, reading still works and the installer tells you how to
retry.

**Updating.** Installing a newer version over the old one keeps your settings,
your pronunciation dictionary, `config/settings.psd1` and
`config/settings.local.psd1`. The factory dictionaries (`config/terms_*.tsv`)
are replaced by the new ones; the previous ones are kept in
`copia_de_config_anterior`, without replacing earlier copies. Read Aloud checks GitHub when it opens and once a
day; if there is a new version, it downloads it, checks its SHA-256 and installs
it when you are not reading. The update check does not include your text
or audio. To stop automatic checks, open Settings > About, turn off "Update
automatically" and then turn off "Tell me when there is a new version".

**From the repository (for developers):**

```powershell
git clone https://github.com/DuqueOM/read_aloud.git
cd read_aloud
.\setup.ps1
.\install_startup.ps1
```

`setup.ps1` downloads the Piper engine and the voice models, which are not in
the repository because they are too large for Git. `install_startup.ps1` keeps
the shortcuts and the engine running every time you sign in to Windows. If you
close it, open it again with **Read Aloud**, on the desktop or in the Start
menu.

If PowerShell refuses to run the scripts, run them this way once:

```powershell
powershell -ExecutionPolicy Bypass -File .\setup.ps1
```

Check that everything is in place:

```powershell
.\read_aloud.ps1 -Diagnose
```

## Usage

Select text in any program and press `Ctrl+Alt+V`. It also works from the
console:

```powershell
.\read_aloud.ps1                                  # read the clipboard
.\read_aloud.ps1 -InputText "Hola, buenos dias"   # read a given text
.\read_aloud.ps1 -Stop                            # stop
.\read_aloud.ps1 -Toggle                          # pause or resume
.\read_aloud.ps1 -Language English                # force the language (or fr, de, pt, it)
.\read_aloud.ps1 -Translate                       # translate the clipboard and read the translation
.\read_aloud.ps1 -MeasureDevice                   # measure the translators on this computer
.\read_aloud.ps1 -ShowPlan                        # show the segmentation, without reading
.\read_aloud.ps1 -ListVoices                      # installed voices
.\read_aloud.ps1 -Diagnose                        # check the installation
```

`-ShowPlan` is the tool for understanding why a sentence was read in one
language and not the other. It shows the text already split, with the voice
assigned to each part, without playing anything.

![-ShowPlan output for the demo text](docs/media/showplan.png)

## How it is built

```
Ctrl+Alt+V                   read_aloud.ps1
  (resident process)           (console)
        |                          |
        +----------+---------------+
                   |
          named pipe read_aloud_pipe
                   |
        read_aloud_daemon.ps1
        resident process
                   |
        +----------+----------+---------------------+---------------------+
        |                     |                     |                     |
   piper.exe es          piper.exe en        servidor_qwen.py      translateLocally.exe
   (model loaded)        (model loaded)      (custom voice, optional) llama-server.exe
                                                                   (translation)
                   |
        floating player
```

The resident process has four threads: the pipe, which queues what arrives;
synthesis, which hands each chunk to the engine of its language; translation,
which opens the translators when they are needed; and the interface, with the
player window. A named mutex keeps a single instance.
When idle, synthesis waits for an event instead of checking its queue, and
the window timer slows from 60 to 250 ms: about 16 ms of CPU every 20 s.

Details in [docs/como-funciona.md](docs/como-funciona.md).

## Languages

The text is split into sentences and each sentence picks its language.
Adjacent sentences in the same language are grouped and read with that voice,
so an English paragraph inside a Spanish text is read in English.

A single English word does not change the voice. Switching voices for one
word sounds worse than adjusting the spelling, so those terms are rewritten
with Spanish spelling before reading: `deploy` becomes `diplói`, `cache`
becomes `caché`, `pull request` becomes `pul rikuést`.

That dictionary is a text file you can edit:
[config/terms_es.tsv](config/terms_es.tsv). It has 250 programming and work
terms. More in [docs/idiomas.md](docs/idiomas.md).

**French, German, Portuguese and Italian (demo)** can be added in the installer
or later in Settings > Languages and voices: a voice, language detection,
translation and dictionary, all offline. They are demos: no speaker of those
languages has reviewed them, only automated tests and AI judges. Italian is read
only with the high-quality voice, which needs an 8 GB NVIDIA card.

## Settings

The most common settings are changed from the gear button on the player. The
rest live in [config/settings.psd1](config/settings.psd1): speed, voices,
chunk size, pauses and skip seconds. Settings that belong to your machine, such
as the custom voice folder, go in `config/settings.local.psd1`, which Git
ignores.

Nothing you change in the panel needs a restart (only the interface language
restarts the reader by itself). After editing `settings.psd1` by hand, close the
process from the console, or with "Close Read Aloud" in the Start menu, and the
next reading starts it again:

```powershell
. .\lib\ReadAloud.Core.ps1
Send-ReadAloudCommand -PipeName 'read_aloud_pipe' -Command @{ cmd = 'quit' }
```

Every value is described in [docs/configuracion.md](docs/configuracion.md).

## Troubleshooting

Always start with `.\read_aloud.ps1 -Diagnose`. The resident process log is
in `read_aloud_piper\runtime\daemon.log`.

Common problems and their fixes are in [docs/problemas.md](docs/problemas.md).

## Custom voice

Besides the Piper voices, Read Aloud can read with
[Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS): with the high-quality voice of
each language, with one created from a 10 to 30 second recording, or with one
trained on your recordings. All of them need an 8 GB NVIDIA card and their own
installation (about 9 GB). Choose them in Settings > Languages and voices; if the
card or the voice is missing, Piper reads as usual.

- [docs/idiomas.md](docs/idiomas.md#las-voces-de-cada-idioma) explains the three
  kinds of voice and how to add one from a file or a recording.

- [docs/voz-personalizada.md](docs/voz-personalizada.md) explains, step by
  step, how to extract a voice from recordings where it speaks alongside
  others, train it and use it in Read Aloud. The code is in
  `voz_personalizada/`.
- [docs/configuracion.md](docs/configuracion.md#voz-propia-con-qwen3-tts) has
  the custom voice settings.
- [docs/adr/](docs/adr/README.md) collects the important decisions of the
  process and why they were made.

## Development

The text logic and the settings have [Pester](https://pester.dev) tests,
including reference reading plans for sample texts. They run on Windows
PowerShell 5.1 and PowerShell 7:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_pester.ps1
```

[tests/README.md](tests/README.md) explains how to run them and how to update
the reference plans. [pre-commit](https://pre-commit.com) checks each commit
with gitleaks, ruff and PSScriptAnalyzer; the CI runs the same checks and
scans the whole history for secrets.

## Repository layout

```
read_aloud.ps1              Entry point
read_aloud_daemon.ps1       Resident process and player
lib/ReadAloud.Hotkeys.ps1   Keyboard shortcuts
stop_read_aloud.ps1         Stop
setup.ps1                   Installs the engine, the voices and the translation
install_startup.ps1         Starts with Windows
config/settings.psd1        Settings
config/terms_es.tsv         Pronunciation dictionary (terms_en.tsv for English)
config/idiomas.psd1         Catalog of languages, voices and dictionaries, with sha256
config/idiomas/             Words and rules of each language
config/traduccion.psd1      What is downloaded for the translation, with its sha256
lib/ReadAloud.Core.ps1      Paths, settings, audio and communication
lib/ReadAloud.Text.ps1      Language, segmentation and normalization
lib/ReadAloud.Languages.ps1 Language catalog: active, main and second language
lib/ReadAloud.Voices.ps1    Piper voices, the fastest one for a slow computer, and Kokoro
lib/servidor_kokoro.ps1     The Kokoro voice on the processor (engine: ReadAloud.Kokoro.cs)
lib/ReadAloud.VoiceModels.ps1  High-quality and custom voices of each language
lib/ReadAloud.Player.ps1    Player: durations, skips and speed
lib/ReadAloud.Translate.ps1 Translation: splitting, choosing the translator and memory
lib/ReadAloud.Translators.ps1  translateLocally and llama-server
lib/ReadAloud.Dictionary.ps1  Panel dictionary
lib/ReadAloud.Cache.ps1     Saved audio and translations
lib/ReadAloud.Events.ps1    Event log
lib/ReadAloud.Settings.ps1  Settings panel
lib/ReadAloud.SettingsDownloads.ps1  Its downloads and repair page
lib/ReadAloud.Components.ps1  State, checksums and removal of each item
lib/ReadAloud.Theme.ps1     Themes and colors
lib/ReadAloud.Strings.ps1   Interface texts in English
lib/ReadAloud.Update.ps1    Updates and diagnostics
lib/ReadAloud.Setup.ps1     Installation progress and errors
lib/servidor_qwen.py        Qwen3-TTS voices process
lib/crear_voz_qwen.py       Prepares a voice from a sample or a recording
lib/qwen_rapido.py          Real-time Qwen3-TTS generation
lib/qwen_bloques.py         Several sentences in one go, split afterwards
instalador/                 Windows installer (Inno Setup)
docs/                       Documentation (Spanish)
docs/adr/                   Decision records
voz_personalizada/          Pipeline to create a custom voice
tests/                      Pester and Python tests
tools/                      Checks for pre-commit and the CI
read_aloud_piper/           Engine, voices and translators (created by setup.ps1)
```

## Support the project

If Read Aloud is useful to you, support it with a star on GitHub or by sharing
the repo with someone who could use it. The code is free, but the love and time
put into every detail is what gives value to what we do, however simple or
small it is.

## Feedback and contact

Found a bug, have an idea or a suggestion? Open an
[issue](https://github.com/DuqueOM/read_aloud/issues) so others can see it and
add to it, or write to me directly at
[duqueortegamutis@gmail.com](mailto:duqueortegamutis@gmail.com). I read
everything.

## Credits and license

The voice engine is [Piper](https://github.com/rhasspy/piper), by Rhasspy,
under the MIT License. The voices come from
[rhasspy/piper-voices](https://huggingface.co/rhasspy/piper-voices) and each
one has its own license, stated on its model card. The natural voice without a
graphics card is [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M), under
Apache-2.0.

The custom voice uses [Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS) and
[Qwen3-ASR](https://github.com/QwenLM/Qwen3-ASR), by Qwen, under Apache-2.0.
The other tools of the pipeline are listed in
[docs/voz-personalizada.md](docs/voz-personalizada.md#herramientas).

Translation uses [translateLocally](https://github.com/XapaJIaMnu/translateLocally)
(MIT) with Mozilla's [Bergamot models](https://github.com/mozilla/firefox-translations-models)
(MPL 2.0), and [llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT) with
Tencent's Hy-MT2 (Apache-2.0). The dictionary uses
[Open English WordNet](https://en-word.net) (CC BY 4.0; Open English Wordnet
is derived from Princeton WordNet by the Open English Wordnet Community), the
[Spanish Wiktionary](https://es.wiktionary.org) (CC BY-SA 4.0, extracted by
kaikki.org) and [WikDict](https://www.wikdict.com) by Karl Bartel, from Wiktionary data via
DBnary (CC BY-SA 4.0).

This repository contains only the scripts that orchestrate all of that,
under the [Apache 2.0](LICENSE) license. The licenses of what is downloaded
during installation are in [NOTICE](NOTICE).
