# Settings

[User guide](guide.md) · [Languages and voices](languages.md) · [Translation](translation.md) · [Troubleshooting](troubleshooting.md) · [Español](configuracion.md)

The common settings are changed in the **settings panel**, with the gear on the
player (see [Settings panel](#settings-panel)). What you choose there is saved in
`read_aloud_piper\runtime\ajustes.json`.

Everything adjustable is in `config/settings.psd1`. If you delete that file, the
program keeps working with the same values. What belongs to your computer, such
as the folder of your own voice, goes in `config\settings.local.psd1`: the same
format, only with the keys that change. Git ignores it, and "Reset everything" in
the panel does not touch it:

```powershell
@{
    QwenWorkDir = 'D:\voices\my_voice'
}
```

From lowest to highest priority: the defaults, `settings.psd1`,
`settings.local.psd1` and `ajustes.json`.

After editing a file by hand, restart Yomika-Voice from the tray icon, or close it
from the console and the next reading starts it again. Changes made in the panel
apply by themselves.

```powershell
. .\lib\ReadAloud.Core.ps1
Send-ReadAloudCommand -PipeName 'read_aloud_pipe' -Command @{ cmd = 'quit' }
```

`.\read_aloud.ps1 -Stop` only stops the reading.

## Voices

| Value | Default | What it does |
|---|---|---|
| `Voices` | `@{ es = 'es_MX-claude-high'; en = 'en_US-lessac-high' }` | The Piper model of each language, without `.onnx`. An active language that is not here uses the voice in `config/idiomas.psd1` |

The file must exist in `read_aloud_piper\voices`. The options are in
[languages.md](languages.md#changing-the-voice). `VoiceEs` and `VoiceEn`, the
names of version 1.5, are still read; within one file, `Voices` wins over them.

## Languages

See [ADR 0018](adr/0018-paquetes-de-idiomas.md).

| Value | Default | What it does |
|---|---|---|
| `Languages` | `@('es', 'en')` | The installed and active languages (two-letter codes): the ones detected when reading, translated and looked up. Spanish is always active |
| `MainLanguage` | `auto` | The language texts are translated into and the dictionary translates to. `auto` is the app language (`Language`) |
| `SecondLanguage` | `auto` | What a text already in the main language is translated into. `auto` is English, or Spanish if the main one is English |
| `FallbackLanguage` | `'es'` | The language used when the text is too short or ambiguous. If you work more in English, set it to `'en'` |

`setup.ps1` also changes `Languages` and installs or deletes what each one needs:

```powershell
.\setup.ps1 -AddLanguage fr       # downloads its voice, measures it and adds it (or de, pt, it)
.\setup.ps1 -RemoveLanguage fr    # removes it and deletes its voices (Spanish cannot be removed)
.\setup.ps1 -Languages es,en,fr   # leaves exactly those and installs the voice of each
.\setup.ps1 -UiLanguage en        # interface language, if you had not chosen another
```

Without options, `setup.ps1` installs or repairs the voice of each active
language. The voice options are in
[languages.md](languages.md#the-voices-of-each-language).

### Your own voice with Qwen3-TTS

| Value | Default | What it does |
|---|---|---|
| `EngineEs` | `auto` | Spanish engine: `auto`, `piper` or `qwen` |
| `EngineEn` | `auto` | English engine |
| `BasicVoice` | `auto` | The voice for what Qwen3-TTS does not read, in Spanish and English: `auto` (Kokoro if it is installed and this computer generates it in less than half its length; otherwise Piper), `kokoro` or `piper` |
| `Engines` | empty | Engine of the other languages, for example `@{ fr = 'qwen' }` |
| `QwenVoices` | empty | Qwen voice of each language, for example `@{ fr = 'alta-fr' }`; without it, yours (`voz_app`) |
| `VoiceNames` | empty | The names you gave the voices |
| `QwenWorkDir` | empty | Working folder of your own voice |
| `QwenMinVramGB` | `7` | Minimum memory of the NVIDIA card to use Qwen |
| `QwenBatch` | `4` | Sentences generated together |
| `QwenBatchChars` | `320` | Character limit per group, so long sentences do not delay the ones behind them. `0` = no limit |
| `QwenBlocks` | `$true` | In Spanish and English, generates the sentences of a paragraph in one go, so the tone does not jump ([ADR 0021](adr/0021-lectura-por-bloques.md)) |
| `QwenIdleMinutes` | `0` | Minutes without reading before Qwen closes; `0` is never |
| `QwenLoadWaitSeconds` | `6` | If you read while Qwen is still loading, how long to wait before the basic voice reads. In Settings: "Read with Piper meanwhile" (6) or "Wait for that voice" (120) |
| `QwenReopen` | `$true` | Load Qwen again as soon as the card is free, after giving it up |
| `QwenReopenFreeGB` | `6` | Free card memory needed to load it again |
| `QwenMinFreeRamMB` | `2400` | Free RAM, in MB, needed to start loading it; `0` is no limit |
| `DeviceProfile` | `'auto'` | How much of the computer is used: `'auto'`, `'limited'`, `'balanced'` or `'maximum'` (see [Computer profile](#computer-profile)) |
| `ReadAhead` | `'auto'` | How much audio is prepared ahead: `'auto'`, `'full'`, `'balanced'`, `'limited'` or `'demand'` (see [Reading ahead](#reading-ahead)) |
| `Performance` | `'rapido'` | `'rapido'` (fast) keeps the voice loaded; `'ahorro'` (saver) loads it when reading and frees it after `SaverIdleMinutes` |
| `SaverIdleMinutes` | `5` | In saver mode, minutes without reading before the voice is freed |

Yomika-Voice reads with the basic voice on any computer. If you also have a
[Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS) voice and an NVIDIA card with
enough memory, `auto` uses it; if either is missing, it keeps the basic voice
without you changing anything. Normally you choose the voice in Settings,
Languages and voices.

**A reading keeps its voice.** One that already played in your own voice does not
switch by itself. If the voice fails, memory is short or the card is busy, what
is already generated plays, the player says what it is waiting for, and it offers
"Use the basic voice", which continues from the same sentence. One that started
with the basic voice stays with it until the end.

**Memory.** Qwen takes about 20 s to load (up to a minute if Windows does not have
its libraries cached) and uses about 5 GB of the card and 2.3 GB of RAM. It opens
with the resident process and stays open. It closes when another program starts
using 1.5 GB more of the card, after a minute without reading, and loads again
when `QwenReopenFreeGB` are free. It does not start loading with less than 4 GB
free on the card or less than `QwenMinFreeRamMB` of RAM. Once loaded, it is not
closed for lack of RAM.

**Speed.** On a laptop RTX 5070, a single sentence takes 1.1 times its length, two
together 0.54 and four together 0.34. That is why the first two or three
sentences are generated together and the next ones in groups of up to `QwenBatch`
while the previous ones play.

**Silences.** Qwen sometimes pauses for almost a second in the middle of a
sentence. Each internal silence over 0.3 s is shortened to 0.3 s without touching
the voice (`--pausa-maxima` in `lib\servidor_qwen.py`; `0` leaves the audio as it
is).

The voice is generated by `lib\servidor_qwen.py`, a Python process that uses, from
the working folder, the `.venv_qwen` environment, the base model in `modelos\hf`
and the chosen voices. What happens inside is in
`read_aloud_piper\runtime\qwen.log`. While a heavy step of the voice training
uses the card, the basic voice reads and Qwen comes back when it ends.

### Checking that the voice does not drift

A Qwen voice can sound like someone else during part of a sentence. With an
`identidad.json` file in the folder of the voice, every two seconds of audio are
compared with the reference. If a part falls below the threshold, that sentence is
generated again and the closest take is kept, for at most two sentences per group.
If it is still below, it is read anyway with the notice that another voice is being
used, and it is not cached.

The threshold belongs to each voice and is measured, not guessed, with
`docs/auditoria/T2/identidad_calibrar.py`. Without the file, nothing is checked.
Changes shorter than two seconds, or very short sentences, may not be detected.

## Voice and rhythm

These, except `SentenceSilence`, are only for Piper.

| Value | Default | What it does |
|---|---|---|
| `LengthScale` | `1.06` | Speed. Higher is slower. `1.00` is the base speed of the model |
| `SentenceSilence` | `0.36` | Seconds of silence after each sentence |
| `NoiseScale` | `0.667` | Variation of the intonation |
| `NoiseW` | `0.8` | Variation of the length of each sound |

## Chunks

`ContinuousAudio` (`$true`) plays the whole reading as one stream, so there is no
handover between files. A pause stops at the exact sample; after ten seconds it
releases the device and later resumes at the same point. If the device fails, the
file player continues from the same sentence. With `$false`, the file player is
always used.

| Value | Default | What it does |
|---|---|---|
| `MinChunkChars` | `25` | Sentences shorter than this are joined to the next one |
| `FirstChunkChars` | `70` | Maximum length of the first chunk. Short, so the voice starts soon |
| `MaxChunkChars` | `180` | Maximum length of the rest. A longer sentence is split at a pause (`;` `:` comma, dash), never at a mark between two digits. `0` splits nothing |

Each sentence is a chunk of audio, and each chunk is what the panel highlights.
Higher values make the highlight less precise and the first word slower to sound.

## Pauses between blocks

The text is divided into headings, paragraphs, table rows and bullets. At the end
of each block a silence is added, in seconds, on top of `SentenceSilence`.

| Value | Default | Where it applies |
|---|---|---|
| `PauseParagraph` | `0.35` | Between paragraphs |
| `PauseBeforeHeading` | `0.55` | Before a heading |
| `PauseAfterHeading` | `0.30` | Between the heading and what follows |
| `PauseTableRow` | `0.18` | Between table rows or bullets |

`0` turns each one off. `.\read_aloud.ps1 -ShowPlan` shows which blocks are
detected in a text and the pause after each chunk.

## Player

| Value | Default | What it does |
|---|---|---|
| `ShowPlayer` | `$true` | Shows the floating window while reading |
| `PlayerAutoClose` | `$true` | Closes it when a reading ends |
| `PlayerAutoCloseTranslation` | `$false` | Closes it when a translation ends |
| `PlayerOpacity` | `0.75` | Opacity when idle, from `0.3` to `1.0` |
| `Language` | `'auto'` | Interface language: `'auto'` (the one of Windows), `'es'` or `'en'`. The reader restarts by itself when you change it in Settings |
| `Theme` | `'system'` | `'system'` (the one of Windows), `'dark'` or `'light'` |
| `Accent` | `'purple'` | `green`, `blue`, `purple`, `pink`, `orange`, `red`, `teal` or `yellow` |
| `SkipSeconds` | `10` | Seconds skipped by the buttons and shortcuts |
| `PlayerScale` | `1.0` | Size of the whole player, from `0.8` to `1.6` |
| `TextFontSize` | `13` | Font size of the text panel, from `10` to `22` |
| `PanelOnShow` | `'recordar'` | Text panel when it appears: `'recordar'` (as you left it), `'abierto'` (open) or `'cerrado'` (closed) |
| `TranslateMarkOther` | `'always'` | What is marked in the small text of a translation: `'always'`, `'auto'` (only long sentences) or `'never'` |
| `ReadTables` | `$false` | Also reads tables, trees and diagrams in the selection. Off, they are skipped unless almost all of the selection is one. See below |
| `HighlightWord` | `$true` | Highlights the word being said, estimated from the length of the audio |

**Tables and diagrams.** From a table copied from a page, each row is read with
its cells, and a cell that spans several rows is repeated in each of them. From a
diagram, its labels are read in the direction of its arrows, with the text on
them and where they branch or go back: "Works (Yes: Publish or No: Fix)". If some
text cannot be placed, the selection is read as it was copied. Its style code is
never read.

With `PlayerAutoClose = $false` the player stays when the reading ends, and play
starts the same text again. The pin next to the X changes the setting of the mode
being shown: pinned means "do not close at the end".

The window appears in the lower right corner and grows upwards when the panel
opens. Drag it by the top tab or by any empty part; double-click to send it back
to the corner. A click makes it opaque while you use it. The position is kept in
`read_aloud_piper\runtime\player.json`.

### Text panel

The `≡` button shows the text being read. The current sentence is highlighted and
what was read is dimmed. The panel scrolls only when the current sentence leaves
the visible area.

Click a sentence to jump to it. Drag to select and right-click to copy; `Ctrl+C`
and `Ctrl+A` work too. Resize it by dragging any edge or corner. On a narrow
player the controls go to two rows and the less used ones to a `...` menu. The
panel shows the original text, not the respelled one: you see `deploy` even if the
voice says `diplói`.

### Playback speed

The colored button next to `+10` shows the speed. A click shows them all, from
0.5x to 2x; the mouse wheel, `Ctrl+Alt+R` and `Ctrl+Alt+L` move one step. The
change is immediate because the audio already generated is played faster, and it
is remembered. `LengthScale` is different: it changes the rhythm the voice
generates.

### Settings panel

Changes are saved by themselves. "Reset everything" deletes them and goes back to
`settings.psd1`. The window hides when it loses focus, unless one of its dialogs is
open; `Esc`, the ✕ and the gear close it too. The desktop and Start menu shortcuts
open it as well.

| Page | What you change | When it applies |
|---|---|---|
| Appearance | App language, theme, accent color, opacity, size, text panel, word highlighting | At once; the language restarts the reader |
| Languages and voices | Add or remove a language, the voice of each one, the high-quality voice, import or create a voice, names, main and second language | When the download ends, or in a few seconds |
| Reading | Skip interval, close at the end, language of ambiguous texts, pauses | At once or in the next reading |
| Translation | On or off, quality, what to do if it is uncertain and its sound, [names and corrections](translation.md#names-and-corrections), subtitles mode, marking, close at the end | At once or in the next translation |
| Dictionary and Anki | Dictionary in the panel, what it shows first, Anki file | At once |
| Pronunciation | Your dictionary, by language and voice | In the next reading |
| Keyboard shortcuts | Each shortcut, and "Reset shortcuts" | At once |
| Models and computer | Downloads and repair, Measure this computer, computer profile, reading ahead, short sample, performance of your own voice, graphics card priority, translator model | When it ends, or in the next reading or translation |
| About | Automatic updates, check for updates, copy diagnostics, the guide, restart | At once |

A row is shown only if it is useful on that computer. The search box finds an
option by its name, its explanation or related words. Voice changes restart only
the voice processes: the sentence being read finishes and the next ones use the
new value.

### Downloads and repair

**Models and computer, Downloads and repair** has everything downloaded
separately: the basic voices, the natural voice without a graphics card (Kokoro,
354 MB), the basic translation, the High one (Hy-MT2 1.8B and 7B) and the
dictionary. Each one says whether it is on the computer, its size and its source.

- **Download** asks first, with the size, the source and the license. You can
  cancel it and keep reading meanwhile. It is used without restarting.
- **Remove** sends it to the Recycle Bin. Automatic updates do not download it
  again.
- **Check and repair** checks what is installed, file by file, and downloads only
  what is damaged.
- What the computer cannot use is disabled, with the reason: High needs 12 GB of
  RAM and AVX2; the 7B, also an 8 GB NVIDIA card.
- Qwen3-TTS is not downloaded from here.

In the console:

```powershell
.\setup.ps1 -Component high         # only that one: voices, basic, high, 7b or dictionary
.\setup.ps1 -RemoveComponent high   # to the Recycle Bin (not the voices)
.\setup.ps1 -Repair                 # checks everything and downloads only what is damaged
```

#### Computer profile

Decides how much memory, processor and graphics card Yomika-Voice can use. It does
not change your settings: the ones it decides are shown disabled and come back
with Automatic. None of them closes your programs or loads what does not fit.

| Profile | Reads with | Translates with |
|---|---|---|
| Automatic | What your settings say. With up to 4.5 GB of RAM or 2 logical processors, the lightest where you have not chosen | The same |
| Limited computer | Piper | The basic translator, on the processor and with low priority |
| Balanced | Your usual voice | The best that fits without closing your voice or putting two heavy models on the card |
| Maximum | Your usual voice, not freed when idle | The best installed that fits; your voice may close while it translates. It first says how much memory it can use and asks |

Below it, a note says which voice and translator would be used now and why. More
in [ADR 0022](adr/0022-perfiles-del-equipo.md).

#### Reading ahead

How much audio is prepared ahead of what is playing, also while paused. More lets
you jump without waiting; less saves processor, battery and disk. A jump to
something not prepared goes ahead of everything else, and you can always go back.

| Mode | Ahead |
|---|---|
| Automatic | The whole text. On battery, or if the audio would take more than 2 GB, about 15 min; on a limited computer, about 3 min |
| Everything | The whole text |
| Balanced | About 15 min |
| Limited | About 3 min |
| On demand | About 30 s |

The minutes are listening time: at 2x, twice as much is prepared. 1 GB is always
left free on the disk. If another program keeps filling it, below 512 MB only
what is about to be heard is generated, and below 256 MB the reading waits and
continues by itself when there is room. More in
[ADR 0023](adr/0023-generacion-anticipada.md).

**Performance**, only with your own Qwen3-TTS voice:

| | Fast (`'rapido'`) | Resource saver (`'ahorro'`) |
|---|---|---|
| Voice loaded | When the reader starts, and again when the card is free | With the first reading |
| First sentence | 1 or 2 s | About 20 s the first time; then 1 or 2 s while it stays loaded |
| Without reading | About 5 GB of the card and 2.3 GB of RAM, given up if another program needs the card | Freed after `SaverIdleMinutes` |

## Updates

| Value | Default | What it does |
|---|---|---|
| `UpdateAuto` | `$true` | When Yomika-Voice opens, and once a day, it looks for the latest release on GitHub; if it is newer, it prepares it in the background and applies it when nothing is playing, with Settings closed and after a minute of silence |
| `UpdateCheck` | `$true` | With `UpdateAuto` off: one query a day that only tells you |

- **With the installer:** it downloads `Yomika-Voice-Setup-<version>.exe`, checks
  its SHA-256 with the `.sha256` of the same release and runs it without windows,
  with the tasks you chose before.
- **In a copy of the repository:** it runs `git fetch` and advances `main` with
  `--ff-only`, only if the copy is on `main`, without changes or commits of its
  own. Otherwise it says so in `daemon.log` and touches nothing.

"Download and install", in About, does the same without waiting. If something
fails, it tries again after 6 hours and reading continues with the version you
had. The installer runs at most twice for the same version; after that it only
tells you.

If Visual C++ is missing, the installer without windows changes nothing, because
nobody would see the administrator prompt. Exit codes for `/VERYSILENT`:

| Code | Meaning |
|---|---|
| 0 | Everything installed |
| 7 | Visual C++ is missing (or Windows did not let it start): nothing changed |
| 101 | The files are there, but no voice works. The reason is in `runtime\setup.log` |
| 102 | It reads, but something of the translation, the dictionary or Kokoro is missing |

The SHA-256 ensures the installer is the one in the release, unchanged on the way.
The installer has no code signature. To review each version before installing it,
turn off "Update automatically".

## Cleanup

| Value | Default | What it does |
|---|---|---|
| `MaxTmpAgeHours` | `6` | Hours that temporary WAV files are kept. They are deleted when the resident process starts |

## Saved audio

Reading a text again, or part of it, does not generate the audio again: each
sentence is kept in `read_aloud_piper\tmp\cache` for a few minutes after its last
use. Changing the voice, the language, the text or a setting that changes the
sound generates new audio. Translations are kept for the same time, but only in
memory.

| Value | Default | What it does |
|---|---|---|
| `AudioCacheMinutes` | `10` | Minutes each sentence and translation is kept after its last use. `0` turns it off |
| `AudioCacheMB` | `300` | Space limit; beyond it, what was used longest ago is deleted |

## Translation

The translation settings are in [translation.md](translation.md#settings).

## Dictionary

| Value | Default | What it does |
|---|---|---|
| `DictionaryPanel` | `$true` | Ctrl+click, or right-click and "Look up", opens the dictionary, if it is installed |
| `DictionaryAnkiFile` | empty | The file where "Save" adds the words. Empty is `Documents\Yomika-Voice\palabras_anki.csv` |
| `DictionaryShow` | `'both'` | When reading without translating, what goes on top: `'both'`, `'definition'` or `'translation'` |
| `DictionaryOwnLanguage` | `$true` | Spanish words with their definition in Spanish. With `$false`, the one of their English translation |

How it is used: [translation.md](translation.md#the-panel-dictionary).

## Event log

| Value | Default | What it does |
|---|---|---|
| `EventLog` | `$true` | Write the event log |
| `EventLogText` | `$false` | Also save the words of each sentence |
| `EventLogMonths` | `12` | Months kept; `0`, all |

The resident process writes what happens in each reading to
`read_aloud_piper\runtime\eventos_YYYY-MM.jsonl`, one JSON line per event. It
shows where and why there are pauses, how each voice performs and which controls
are used. It never leaves your computer.

For each sentence it saves its features (characters, words, figures, acronyms and
commas), not its words. With `EventLogText = $true` the text is saved too: turn it
on for a few days to find which sentence caused a problem, then turn it off. The
text of a translation is never written.

Each line starts with the time (`t`) and the type (`tipo`). Field names are in
Spanish:

| Type | When |
|---|---|
| `inicio` | The reader starts |
| `lectura` | The whole text is split into chunks: how many, the language, the estimated length and the times until the window and the first batch |
| `fragmento` | The audio of a sentence arrives: the engine, its length and how much margin was left |
| `grupo` | A group of sentences is generated: the engine, why that one, how long it waited and took |
| `espera` | The player had to wait for audio: the reason and the seconds |
| `accion` | Pause, resume, skip, speed or panel, and whether by mouse, shortcut or pipe |
| `fin` | The reading ends or is stopped: the reason, the waits and the time to the first advance of the player clock |
| `traduccion` | A translation ends or fails: the languages, the translator and the sizes |
| `error` | An unhandled error in the window |

Every field is explained in [configuracion.md](configuracion.md#registro-de-eventos)
(in Spanish). For a summary by day:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\resumen_eventos.ps1 -Dias 3 -Esperas
```

## Keyboard shortcuts

Change them in Settings, **Keyboard shortcuts**: click one and press the new
combination (`Esc` cancels, `Del` turns it off). It applies at once and tells you
if another action, Windows or another program already uses it. They can also be
set in the files:

| Setting | Default | Action |
|---|---|---|
| `HotkeyRead` | `Ctrl+Alt+V` | Read the selection |
| `HotkeyStop` | `Ctrl+Alt+X` | Stop |
| `HotkeyToggle` | `Ctrl+Alt+P` | Pause or resume |
| `HotkeyBack` | `Ctrl+Alt+,` | Back `SkipSeconds` |
| `HotkeyForward` | `Ctrl+Alt+.` | Forward `SkipSeconds` |
| `HotkeyFaster` | `Ctrl+Alt+R` | Faster |
| `HotkeySlower` | `Ctrl+Alt+L` | Slower |
| `HotkeyTranslate` | `Ctrl+Alt+T` | Translate the selection |

You do not need to copy first: the shortcut copies the selection by itself and
leaves the clipboard as it was.

- On keyboards where `Ctrl+Alt` is `AltGr`, a shortcut that would type a character
  in one of your installed layouts is not activated, so you do not lose that
  character. Settings marks it with `!` and says which one.
- `Ctrl+Shift+arrows` and `Ctrl+Alt+Del` are rejected, because Windows uses them.
- If another program already has a shortcut, Yomika-Voice cannot take it: it says
  so with a balloon and in `daemon.log`.
- The format is the modifiers (`Ctrl`, `Alt`, `Shift`, `Win`) and the key joined
  with `+`. Keys: letters, digits, `F1` to `F24`, `Space`, `Enter`, arrows,
  `Home`, `End`, `PageUp`, `PageDown`, comma, period, `[` `]` and the media keys
  (`MediaPlayPause`, `MediaNext`, `MediaPrevious`, `MediaStop`), which can go
  alone. An empty value (`''`) turns the shortcut off.
- An installation from version 1.2.0 to 1.3.5 keeps `Ctrl+Shift+...` values in
  its `settings.psd1`. If they are exactly the old defaults, they are read as the
  ones in the table. To keep an old one, set it in Settings.

## Available commands

To control the reader from another program, write a JSON line to
`\\.\pipe\read_aloud_pipe`:

| Command | Effect |
|---|---|
| `{"cmd":"speak","text":"...","lang":"Auto"}` | Reads that text |
| `{"cmd":"stop"}` | Stops and hides the player |
| `{"cmd":"toggle"}` | Pauses or resumes |
| `{"cmd":"back"}`, `{"cmd":"forward"}` | Back or forward `SkipSeconds` |
| `{"cmd":"louder"}`, `{"cmd":"quieter"}` | Volume up or down one step (5 %) |
| `{"cmd":"prev"}`, `{"cmd":"next"}` | Previous or next sentence |
| `{"cmd":"faster"}`, `{"cmd":"slower"}` | Speed up or down one step |
| `{"cmd":"panel"}` | Shows or hides the text panel |
| `{"cmd":"settings"}` | Opens the settings |
| `{"cmd":"ping"}` | Does nothing; to test the connection |
| `{"cmd":"translate-read","text":"..."}` | Translates that text, opens the panel and reads the translation |
| `{"cmd":"translate","text":"..."}` | Translates and leaves the result in `daemon.log`, without reading (accepts `quality`, `priority`, `model` and `where`) |
| `{"cmd":"translate-voice"}` | Gives the graphics card back to your own voice |
| `{"cmd":"translate-unload"}` | Closes the translators |
| `{"cmd":"measure"}` | Measures the translators ([translation.md](translation.md#measure-this-computer)) |
| `{"cmd":"quit"}` | Closes the resident process |

`lang` accepts `Auto`, `Spanish`, `English` or the code of an installed language
(`fr`, `de`, `pt`, `it`).

The pipe is one-way: the resident process reads but never answers. It exists only
while it is listening, so being able to open it tells you it is alive. Open it
with `GENERIC_WRITE` and `OPEN_EXISTING`, write the line ending in a newline and
close it.
