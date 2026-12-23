# Quick translation

[User guide](guide.md) · [Settings](settings.md) · [Languages and voices](languages.md) · [Troubleshooting](troubleshooting.md) · [Español](traduccion.md)

Select a text in English or Spanish and press **Ctrl+Alt+T**. Yomika-Voice
translates it into the other language, opens the panel with the translation in
large type and the original in small type underneath, and reads it with the
voice of the target language. Everything runs on your computer: no connection,
no account, and the text is not sent to any server.

With more languages installed (French, German, Portuguese or Italian; see
[languages.md](languages.md#more-languages-demo)), a text is translated into
your main language, and one that is already in your main language, into the
second one. Choose both in Settings, Languages and voices.

The first sentence plays right away and the panel fills in as the next
paragraphs arrive. Clicking a sentence continues reading from there, as in a
normal reading.

The design, the measurements and the discarded alternatives are in
[ADR 0016](adr/0016-traduccion-local.md) (in Spanish).

## How to use it

| What | How |
|---|---|
| Translate the selection | `Ctrl+Alt+T` (change it in Settings, Keyboard shortcuts) |
| Translate what is being read | The language button on the player, next to `≡` |
| Copy the translation | The copy button on the player, while a translation is being read |
| From the console | `.\read_aloud.ps1 -Translate` translates the clipboard |

The mode label on the player says **Translation · auto › ES** (or
**auto › EN**) while a translation is being read: the source language is
detected and the target is the other one. When it ends, the player stays open so
you can read the panel, unless you turn on "Close the player when a translation
ends" (in Settings, or with the pin next to the X while a translation is shown:
pinned means "do not close at the end").

In the panel, each sentence has its other version right below it. Bergamot is
asked sentence by sentence, so each sentence always has its own. Hy-MT2 is asked
for the whole paragraph, which gives it the context (who a pronoun refers to,
the gender of an adjective), and its translation is then split into sentences.
If Hy-MT2 joins or splits sentences and they no longer match, that piece is
shown whole with its original sentences below.

In long sentences, the small text marks with the accent color the part that goes
with what is playing. Bergamot reports where each marked piece ended up in the
translation, even when the word order changes; with Hy-MT2, that signal is
transferred by comparing words, so it is close but not always exact. Without
Bergamot installed for those languages, the mark is proportional. Change it in
Settings, Translation, "Mark what is being read in the other version": Always
(default, short sentences are marked whole), Automatic (only the long ones) or
Never.

**Subtitles mode** (Settings, Translation, or the subtitles button on the player
while a translation is being read) reads the original with the voice of its
language and shows the translation under each sentence, highlighted at the same
time. It works in both directions. The button continues at the current sentence
in the other mode, and what is already translated is not translated again.

The word being said is highlighted a little more inside its sentence (Settings,
Appearance). The voices do not report when each word sounds: it is estimated
from the length of the audio, so it can be a word ahead or behind. The
equivalent word in the other language is not marked.

## The two levels

| Level | Engine | Download | When |
|---|---|---|---|
| Basic | Mozilla's [Bergamot](https://browser.mt/), with [translateLocally](https://github.com/XapaJIaMnu/translateLocally) | 112 MB | On any computer. Instant but literal: idioms come out word for word. |
| High | Tencent's [Hy-MT2 1.8B](https://huggingface.co/tencent/Hy-MT2-1.8B-GGUF), with [llama.cpp](https://github.com/ggml-org/llama.cpp) | 1.17 GB | With 12 GB of RAM and a processor with AVX2. Much more natural. |
| High, on the graphics card | [Hy-MT2 7B](https://huggingface.co/tencent/Hy-MT2-7B-GGUF) | 4.6 GB more | With a graphics card of 8 GB or more. The best quality. |

With **Automatic** quality (the default), Yomika-Voice chooses for each
translation the best one that fits in memory at that moment. If a translator
does not fit, it uses the next lighter one and writes it in
`read_aloud_piper\runtime\daemon.log`.

Quality scores from two blind automatic judges on 20 Spanish and English texts,
out of 5: Hy-MT2 7B 4.28 and 4.58; Hy-MT2 1.8B 3.49 and 3.54; Bergamot 2.41 and
2.50. For the demo languages, with other texts and also two automatic judges:
in French the weakest direction was from Spanish (Bergamot 2.51, 1.8B 3.22, 7B
4.43); the average of German, Portuguese and Italian, with easier sentences, was
3.88, 4.26 and 4.74. No speaker of those languages has reviewed them.

## When a translation is uncertain

Before reading a translation, Yomika-Voice compares it with the original. It
looks at values, not at spelling: "1,200" and "1.200", "8 billion" and "8 mil
millones", or "21st century" and "siglo XXI" are the same.

| What it finds | What happens |
|---|---|
| A figure, unit or name that changed, a lost negation, a missing part, or text left untranslated | It is not read. The High translator tries once more, sentence by sentence; if it still fails, the original is read, with a notice |
| The same figures in another order, or one of your terms not used | It depends on "If the translation is uncertain", below |
| Punctuation that is missing, such as an opening "¿" | It is read, with a notice |

**Settings, Translation, If the translation is uncertain:**

- **Best eligible translation with a warning** (default): reads the translation
  and tells you to check that sentence.
- **Original with a warning:** reads the original of that part.
- **Pause and ask:** stops and lets you choose, also when the translation would
  not be read.

In subtitles mode the original is what you hear, so an uncertain subtitle is
hidden instead.

**Sound for uncertain translations** adds a short sound to the notice. It is off
by default.

This check catches slips that can be compared, not every mistake. A fluent
sentence with the wrong meaning can pass. Check the original, right below, when
it matters.

## Names and corrections

In **Settings, Translation, Names and corrections**, write one entry per line, up
to 32 lines of 100 characters:

```
Yomika-Voice
pull request = solicitud de cambios
```

- A **name** alone is not translated. Capital letters count.
- **Term = translation** makes the translator use your wording. It works
  in both directions between your main language and the other one. Yomika-Voice
  tells which side is in which language by the words; if it cannot, it takes the
  translation to be in your main language.

Press **Save**. It applies from the next reading. To undo a correction, remove
its line and save, or press **Undo** to go back to the previous list. The list
stays on this computer.

High quality receives the terms with the text and fits them into the sentence.
Basic puts them in place of its own word, so the words around them may not always
agree.

## Your own voice and the graphics card

A [custom voice](voz-personalizada.md) takes about 5 GB of an 8 GB card, so it
does not fit alongside the large translator. If you have both, Settings shows the
**graphics card priority**:

- **Own voice:** the voice stays. The translation uses whatever fits next to it
  (on an 8 GB RTX, Hy-MT2 1.8B on the processor).
- **Translator:** the voice gives the card to the large translator and Piper
  reads. Switching takes about 5 s.
- **Automatic:** chooses the best balance between translation quality, voice
  quality, time to the first sound and how much the voice slows down.

**Go back to my own voice automatically** (on by default): if the voice gave up
the card, it returns after some minutes without translating (15 by default),
never in the middle of a reading. The player says so and the tray icon offers
**Back to my own voice** meanwhile. Returning takes from 18 s to a minute, and
Piper reads until then.

## Measure this computer

**Measure this computer** in Settings (or `.\read_aloud.ps1 -MeasureDevice`)
first measures the chosen Piper voices, then how long each translator that fits
takes to translate a sentence. Automatic uses those figures instead of the ones
from a reference computer. It takes a few seconds per voice and translator, and
does not make your own voice give up the card. The results are in
`read_aloud_piper\runtime\voces_equipo.json` and `perfil_equipo.json`.

## Installation

The installer shows the translation on its tasks page, with the size and license
of each part. From the repository:

```powershell
.\setup.ps1                     # the basic one (and repairs what was there)
.\setup.ps1 -TranslationHigh    # also Hy-MT2 1.8B and llama.cpp
.\setup.ps1 -Translation7B      # also Hy-MT2 7B
.\setup.ps1 -SkipTranslation    # without translation
.\setup.ps1 -OnlyTranslation -TranslationHigh   # only the translation
```

The basic translator of each language you add (about 52 MB) is installed with
it, if the Spanish and English one is installed. Hy-MT2 covers them all without
downloading anything else.

Everything is downloaded from its source and checked with SHA-256 before it is
used (the list is in [config/traduccion.psd1](../config/traduccion.psd1)); what
does not match is not installed. With `-LocalSource C:\folder`, setup takes the
files from that folder, with their original names, to install offline. In
Settings, Models and computer, **Downloads and repair**, each translator can be
downloaded, removed or repaired separately.

Everything goes in `read_aloud_piper\traduccion`:

```
traduccion\
  translateLocally\translateLocally.exe
  translateLocally\models\en-es-base-memory\   (and es-en-base-memory)
  llama\llama-server.exe                        (the Vulkan build of llama.cpp)
  modelos\Hy-MT2-1.8B-Q4_K_M.gguf               (and Hy-MT2-7B-Q4_K_M.gguf)
```

translateLocally keeps the number of threads in `HKCU\Software\translateLocally`
(Yomika-Voice sets 4, so the voice does not slow down) and leaves an empty folder
in `%APPDATA%\translateLocally`. Uninstalling does not touch them, because a
separate copy of translateLocally uses them too. From the `traduccion` folder,
only what `setup.ps1` downloaded is deleted: a model you added by hand stays.

## The panel dictionary

Ctrl+click a word in the text panel, or right-click and choose **Look up**. With
2 to 6 words selected on one line, right-clicking inside the selection looks up
the whole phrase. A normal click still continues reading from that sentence. A
small window opens above the player with:

- **The title:** the word, or the set phrase it belongs to, its pronunciation
  (IPA), **Listen** and its irregular forms.
- **In this sentence:** the translation of the word that appears in the
  translation of that sentence, and where that sentence comes from ("Sentence
  translated by Hy-MT2 7B"). If no translation of the word appears in the
  sentence, the title becomes **First meaning in the dictionary**, which does not
  depend on the sentence.
- **Definitions:** up to three, in the language of the word: WordNet for English
  and Wiktionary for Spanish, with synonyms. If a Spanish word is not in
  Wiktionary, you see the definition of its English translation. The first one is
  the most common, not always the one in that sentence. When it cannot be linked
  to the translation above, it is titled **First definition in the dictionary**.
- **More meanings:** the other senses by category, with examples, synonyms and
  the sources with their licenses. The translations of definitions and examples
  are automatic, by Bergamot, and some come out odd. Click a meaning to choose it
  before saving.
- **Save:** adds a row (word, sentence, translation, definition and date) to
  `Documents\Yomika-Voice\palabras_anki.csv`, with the header lines Anki reads
  when importing. The same word with the same sentence is not repeated.
- **Explain in this sentence:** only with Hy-MT2 7B and an NVIDIA card. It opens
  the model when you press it and asks for the translation of the word in that
  sentence and a short explanation. If the model answers something different, the
  window also shows what the dictionary suggested. If Hy-MT2 7B is already open,
  the short question is asked by itself, which takes 1 or 2 seconds.

When reading without translating, choose what is shown first in Settings,
Dictionary and Anki: definition and translation, or only one of them.

**Set phrases.** A word such as `give` in "She decided to give up smoking" is also
looked up inside its phrasal verb, together ("look forward to") or separated by up
to 3 words ("turn the light off"). The translation of the sentence decides which
goes on top, and the other option is one click away. In a test with 94 cases, 42
of 47 phrases were recognized and 35 had an acceptable translation on top; 5 of
the 15 sentences that only looked like phrases were wrong, with the single word
one click away.

A word that is missing in a language pair is looked up through English, and each
meaning says which English word it went through.

The dictionary opens in the background at startup. The first lookup takes 0.6 to
0.8 s and the next ones 0.1 to 0.2 s. Turn it off in Settings, Dictionary and
Anki.

**Installing it.** `setup.ps1` installs it by default
([ADR 0017](adr/0017-diccionario-en-el-panel.md)): Open English WordNet 2025
(CC BY 4.0), the Spanish definitions from Wiktionary (CC BY-SA 4.0, by
kaikki.org) and WikDict (CC BY-SA 4.0). It is a 22 MB download and about 80 MB
installed, in `read_aloud_piper\diccionario`.

```powershell
.\setup.ps1 -SkipDictionary     # without the dictionary
.\setup.ps1 -OnlyDictionary     # only the dictionary
```

## Other models, by hand (for developers)

Yomika-Voice also recognizes Google's **TranslateGemma 4B**, which scored between
the two Hy-MT2 models in the blind test (4.05 and 4.40). It is not downloaded for
you: the official repository requires an account and accepting the
[Gemma terms](https://ai.google.dev/gemma/terms), and the copies that need no
account are from third parties.

1. Download the Q4_K_M GGUF, for example `translategemma-4b-it.Q4_K_M.gguf` from
   [mradermacher/translategemma-4b-it-GGUF](https://huggingface.co/mradermacher/translategemma-4b-it-GGUF)
   (2.5 GB), and read its terms.
2. Check its SHA-256:

   ```powershell
   (Get-FileHash .\translategemma-4b-it.Q4_K_M.gguf -Algorithm SHA256).Hash
   ```

   When that copy was tested (November 2026) it was
   `81200d03e843d2ec1ece6eeafe7d13cb6e5211e1fcd336ade55790b683a08330`.
3. Put it in `read_aloud_piper\traduccion\modelos`, with a name that starts with
   `translategemma-4b` and ends in `.gguf`. It needs llama.cpp, from the High
   level (`.\setup.ps1 -OnlyTranslation -TranslationHigh`).
4. Choose it in Settings, Models and computer, **Translator model**, or let
   Automatic use it when it fits.

A GGUF with another name is not used: its template and its quality are unknown.
Adding another family needs its template in `Get-TranslationRequest` and its
entry in the catalog of `lib/ReadAloud.Translate.ps1`.

## Settings

| Setting | Default | What it does |
|---|---|---|
| `Translate` | `$true` | Translation on |
| `TranslateQuality` | `'auto'` | `'auto'`, `'basic'` (Bergamot) or `'high'` (a language model) |
| `TranslateReview` | `'A2'` | If the translation is uncertain: `'A2'` reads it with a notice, `'A1'` reads the original, `'B'` asks |
| `TranslateReviewSound` | `$false` | A sound with that notice |
| `TranslateGlossary` | `@()` | Names and corrections, such as `@('Yomika-Voice', 'pull request = solicitud de cambios')` |
| `TranslatePriority` | `'auto'` | `'auto'`, `'voice'` or `'translation'`, when your own voice and the best translator do not fit together |
| `TranslateAutoReturn` | `$true` | Go back to your own voice automatically |
| `TranslateReturnMinutes` | `15` | Minutes without translating before going back |
| `TranslateSubtitles` | `$false` | Subtitles mode |
| `TranslateModel` | `''` | The translator model (`'hymt2-1.8b'`, `'hymt2-7b'`, `'translategemma-4b'`) |
| `TranslateDevice` | `'auto'` | Where the model runs: `'auto'`, `'gpu'` or `'cpu'` |
| `TranslateIdleMinutes` | `10` | Minutes without translating before the translator closes |
| `HotkeyTranslate` | `'Ctrl+Alt+T'` | The shortcut |

Translations are kept for `AudioCacheMinutes` (10) in the memory of the resident
process, so the same text is not translated twice. They are not written to disk.
See [settings.md](settings.md#saved-audio).

## If something fails

- **No translator installed:** use the button that opens **Downloads and
  repair**, or `.\setup.ps1 -Component basic`.
- **The file is not the expected one (sha256 …)** when installing the basic
  translator: translateLocally only publishes a test build under the `latest`
  tag, and if its author changes it the SHA-256 no longer matches. Reading still
  works; open an issue so the SHA-256 can be updated.
- **It uses Basic although you asked for High:** the model did not fit in memory
  at that moment. `daemon.log` says how much it needed and how much there was.
- **It reads the original instead of the translation:** see
  [When a translation is uncertain](#when-a-translation-is-uncertain).
  `daemon.log` counts how many parts were uncertain and why, without their text.
