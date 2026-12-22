# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.11.0-rc.14] - 2026-12-22

Local release candidate.

### Fixed

- Importing or creating a Qwen3-TTS voice checks the free memory first, like loading the custom voice does. With less than `QwenMinFreeRamMB` it stops, says how much is missing and leaves nothing half installed. Both also give memory back to Windows while the model loads and reads the recording.

## [1.11.0-rc.13] - 2026-12-22

### Changed

- A reading that already played in your custom voice never switches to the basic voice on its own. If the voice fails, memory is short or the graphics card is taken, the audio that is ready keeps playing, the player says what it is waiting for, and "Use the basic voice" continues from the same sentence.
- The custom voice does not load when Windows cannot report how much memory is free.
- The custom voice does not start loading with less than 2.4 GB of free memory (`QwenMinFreeRamMB`), because loading it takes up to 1.4 GB for a few seconds. The player says so, reads with the basic voice until the end of that reading, and loads the custom voice by itself when there is room. A voice that is already loaded stays.
- Uninstalling removes what Read Aloud downloaded and keeps what you added by hand to the same folders: other Piper voices, `.gguf` models, translation pairs or dictionaries.

### Added

- Importing a custom voice exported as a package (`paquete.json`) checks its format version and the SHA-256 of every file before copying anything. Voices without a package still import as before.

### Fixed

- The player's speed, volume and "..." menus work with the keyboard. Before, the volume could not be changed and the "..." options could not be reached. Opening one with Space moves the focus into it, the arrow keys move or change the value, Escape closes it, and the focus returns to its button.
- The control with the keyboard focus is also visible on sliders, on the position bar and in the pronunciation list. The mark Windows draws is black and could not be seen on the dark theme.
- Notices in a narrow player wrap to a second line instead of being cut.
- If continuous audio fails in the middle of a sentence, the file player continues from where it stopped. It gets a file with only the rest of the sentence instead of seeking inside the whole one, which could repeat or skip up to a second. A short silence while it opens can remain.
- If the audio device disappears just as another file is opened and then comes back, the new file plays instead of the previous one.
- A silent uninstall keeps your settings, history, pronunciation dictionary and configuration copies. It used to delete them without asking. Only answering No to the question deletes them, and the question now lists what would be deleted.
- Uninstalling keeps `config/settings.psd1`, also after updating from a version that had marked it for removal. If a copy cannot be saved first, nothing is uninstalled.
- Updating no longer replaces an earlier copy in `copia_de_config_anterior`. Dictionaries edited by hand survived one update but were lost in the next.
- Uninstalling leaves the registry key and folder of translateLocally alone, because the separate program of that name uses them too.
- If the data folder is a link to another drive, uninstalling does not delete anything there.
- Uninstalling and keeping the data no longer leaves the Kokoro voice behind (354 MB).

## [1.11.0-rc.12] - 2026-12-22

Local release candidate. It adds everything finished after rc.11.

### Added

- Computer profiles in Settings, Models and computer: Automatic, Limited computer, Balanced and Maximum. A profile does not overwrite your settings; the ones it decides are shown as disabled and come back with Automatic. Maximum first shows how much memory it can use and asks for confirmation. It uses the best installed translator that fits, and closes the custom voice while translating if both do not.
- Settings explain which voice and translator would be used right now, and why a better one is not.
- Reading ahead, in Settings, Models and computer: how much audio is prepared ahead of what is playing. Automatic (the default) prepares everything, as before, except on battery, on a limited computer or for very long texts. You can also choose Everything, about 15 minutes, about 3 minutes or about 30 seconds. If there is not enough disk space for Everything, the player says so.
- A short sample of the current voice in Settings. It can be cancelled, pauses and resumes what was being read, and never loads the custom voice.

### Changed

- Long texts start playing right away. Only the beginning is prepared first, and the rest is prepared while it plays. On the test computer, a 200,000-character text started after 0.9 seconds instead of 21. You can jump to a part that is not prepared yet.
- Preparing the text of a reading is about four times faster per sentence. The result is the same.
- The text panel uses less memory with long texts and shows them sooner.
- A reading that starts with the basic voice keeps it until the end instead of switching when the custom voice finishes loading. The next reading uses the custom voice.

### Fixed

- Pressing forward or back several times in a row moves that far, also while the audio is still being generated. In a long sentence it used to stay in the same place.
- Going back after a reading ends continues from there. Play used to start over, and the previous sentence was read alone and then stopped.
- Audio kept for replay is trimmed to its limit (`AudioCacheMB`) while a long text is being generated too. It used to grow until the voice was idle, so long readings took twice the disk space.
- Read Aloud checks the free disk space before writing each group of sentences. Below 512 MB it only generates what is about to be heard; below 256 MB it stops writing, says so, and continues by itself when there is space.
- A slow voice process that is still working is no longer mistaken for a stuck one. If it is really stuck, stopping or asking for another reading replaces it after 3 seconds instead of 15, and closing Read Aloud does not wait for it.
- If a voice process stops answering, it is closed and the sentence is generated again. The player used to stay on "Preparing the audio..." and no other reading worked until Read Aloud was restarted.
- Loading the custom voice no longer takes almost all the system memory, and it keeps much less of it afterwards.
- Screen readers are told when a notice in the player or in Settings changes, such as "Preparing the audio..." or running out of disk space. The notices were on screen but never announced.
- The notice shown when audio fails fits in the player. The end, which says what to do, was cut off.
- Clicking the gear while Settings is open closes it. It used to close and open again.
- After jumping ahead and going back, the sentences in between are generated next. They used to wait until the rest of the text was generated. The same applies to a sentence whose audio failed.
- With several NVIDIA cards, free memory is measured on the same card the voice uses. The largest card used to be measured while the voice loaded on the first one.
- A leftover GPU mark whose process number was reused by another program no longer keeps the custom voice from loading. A mark that is still being written counts as busy.
- If continuous audio fails while a reading is paused, the backup player no longer starts playing on its own.
- Stopping a reading also stops generating the rest of it. The voice used to keep working in the background until the end of the text.
- A reading no longer opens the custom voice when the GPU has less free memory than the model needs (4 GB). It used to fill the card and take system memory. The basic voice reads, and the custom voice loads when there is room.
- A "voice ready" signal left by an earlier start of the custom voice is ignored.

## [1.11.0-rc.11] - 2026-12-22

Local release candidate.

### Fixed

- Audio saved incomplete by an earlier version is no longer reused after updating, and its expiry is no longer renewed. The sentence is generated again.
- Waiting for Piper to finish a file stops as soon as another reading is requested, so it no longer delays that reading by up to 4 seconds. The wait also covers a file that another program holds for a moment.
- A silent installation without Visual C++ stops before changing anything (exit code 7). The permission prompt used to open where nobody could see it, and the installer waited and then reported success. Automatic updates only notify in that case, and "Download and install" opens the wizard.
- The installer exits with 101 when no voice works and 102 when part of the translation, dictionary or Kokoro is missing, instead of 0.
- Stopping a translation while the custom voice is releasing the GPU or the translation model is loading now cancels it and gives the GPU back. It used to load the model anyway and keep the custom voice paused for 15 minutes. A second translation requested meanwhile keeps what is already loading.
- Asking for a translation while the custom voice is still loading no longer waits for it to finish. That wait could add about 25 seconds.
- If the translation model on the GPU crashes, the custom voice comes back after the current reading instead of 15 minutes later.
- A long translation releases the GPU between two parts when a training step marks it as busy. The rest is translated on the processor.

### Changed

- The voice identity check can cover sentences of 1.5 to 2 seconds. It applies only after calibrating the voice again, if the calibration confirms that the same threshold works. The log also records how much treble a doubtful take has.

## [1.11.0-rc.10] - 2026-12-21

Local release candidate.

### Fixed

- Wait for Piper to finish writing each audio file. On a busy computer the end of a sentence could be cut off, and the shortened audio was kept for later readings.
- Keep the current step on screen during setup; the text sometimes went back to "Starting..." for a moment.
- Setup checks Visual C++ first. On a clean Windows the permission prompt used to appear after the voice downloads, and if nobody answered it in time the installation was left incomplete.
- Turn off ONNX Runtime telemetry before the custom voice loads. The Linux build tried to reach Microsoft from the voice process; that code was not found in the Windows build we reviewed.
- Custom Qwen voices say the connecting word in percent ranges such as "10-15%".
- Screen readers get the visible text of buttons that have one, the text panel has a name, and buttons that change state update their name.
- The player's "Hide the text" button was in Spanish in the English interface, and several Spanish player texts were missing accents.
- Gray text in the player, settings and dictionary meets a 4.5:1 contrast ratio in both themes.
- The Spanish installer summary shows the setup type in Spanish.
- `NOTICE` lists the German, Portuguese and Italian voices.

## [1.11.0-rc.6] - 2026-12-21

Local release candidate.

### Changed

- `ContinuousAudio` is on by default, including for existing settings files that do not mention it. Set it to `$false` to always use the file player. If the device fails, the reading continues with the file player from the same sentence.

### Removed

- Experimental PCM preloading (`PcmPreload`), which continuous audio replaces. An old settings file that still has the key loads normally.

## [1.11.0-rc.5] - 2026-12-21

Local release candidate. The evaluation copy enables `ContinuousAudio` in place of PCM preloading.

### Added

- Experimental `ContinuousAudio` output: a whole reading plays as one stream, so there is no handover between sentence files. Falls back to the file player on the same sentence if the device fails. Off by default.
- Voice identity check for calibrated custom voices. A sentence where the voice drifts is generated once more, the closer take is kept, and a sentence that still differs shows the existing notice and is not cached. Inactive until the voice has its own `identidad.json`.

### Fixed

- Piper and Kokoro read space-separated thousands ("10 000 meters"), hyphen and dash ranges ("5-8 km"), "10,000 pesos" in Spanish and "$20" or "8 km" in English correctly. The earlier number fixes covered Qwen only.
- When a custom voice is still loading or has released the GPU, the fallback voice receives numbers written for its own engine. "10 000 meters" was read digit by digit.
- Custom Qwen voices say the connecting word in unit and currency ranges. "5-8 km" and "$20-$30" lost it in Spanish and became "minus" in English.
- Translate the "Using a different voice" notice in the English interface.

## [1.11.0-rc.4] - 2026-12-21

### Fixed

- Require a confirmed release of the GPU before starting an exclusive translation model. Recheck available memory before launch and restore the voice reservation on failure. The local evaluation profile continues to use Piper and Bergamot.

## [1.11.0-rc.3] - 2026-12-21

### Added

- Experimental PCM preloading for compatible adjacent phrases, with sentence timing and fallback to individual files. Enabled in the local evaluation copy only.

## [1.11.0-rc.2] - 2026-12-21

### Fixed

- Keep automatic updates pending while a reading is paused, including pauses over one minute.
- Reject inconsistent RIFF lengths, partial audio frames and invalid PCM headers.
- Replace cached audio atomically and retain the previous copy if replacement fails.

## [1.11.0-rc.1] - 2026-12-21

Local release candidate based on 1.10.3. Includes both pending 1.10.4 fixes.

### Fixed

- Read both ends of currency, unit and percentage ranges and refresh affected audio.
- Keep related text together at chunk boundaries and distinguish cached audio by voice.
- Improve pause handling and queued playback when text arrives in batches.

### Changed

- Queue translation units in reading order and preserve the original for review.
- Improve fallback voice selection and GPU memory reservation.
- Provide a separate local Piper and Bergamot evaluation profile with its own controls.

## [1.10.3] - 2026-12-19

### Changed

- When rereading a long document, playback can start as soon as the next audio clip is ready, even if many more clips are cached.
- Preparing text with units takes less work.

### Fixed

- Qwen3-TTS now spells out supported percentages, phone numbers with an explicit label, version numbers and grouped quantities with units in Spanish and English. It also handles Spanish amounts such as "1.234,56 euros". Previously cached Qwen audio for numbers is regenerated when needed.
- Qwen3-TTS is less likely to cut a multiword sentence after its first syllable when generating several sentences together.

## [1.10.2] - 2026-12-17

### Fixed

- The high-quality voice (Qwen3-TTS) misread or babbled over numbers with
  leading zeros ("0027, Profiles...") and sometimes skipped a number that opens
  a sentence ("27, Profiles..."). In Spanish and English they are now given to
  the voice in words. In our test, rows with the right number went from 0 of 35
  to 35 of 35, and from 27 of 35 to 35 of 35.

## [1.10.1] - 2026-12-17

### Changed

- The high-quality voice (Qwen3-TTS) drops the sentences it was generating when
  they are no longer needed: after skipping to a sentence without audio, or when
  another reading starts. In our test the average wait after nine skips in a row
  went from 8.0 s to 4.7 s, and the longest from 11.6 s to 5.7 s.

### Added

- "Add a voice from a file": a Qwen3-TTS voice now reads a test sentence, as
  Piper voices already did. If it cannot, it is not added and the app says why.
- Documentation: what each voice engine can do, and two proposals for later
  (reading by paragraphs in more languages, and choosing the Kokoro voice).

## [1.10.0] - 2026-12-17

### Added

- `setup.ps1` creates a "Read Aloud" shortcut on the desktop and in the Start
  menu when installing from the repository.
- `QwenBlocks`: `$false` goes back to reading sentence by sentence.

### Changed

- The high-quality voice (Qwen3-TTS) reads the sentences of a paragraph in one
  go, in Spanish and English, always starting from the same short sample of its
  own voice. Jumps of more than 3 semitones between sentences go from 38 % to
  12.5 %. The sample is made once per voice and language and stays on the
  computer. See ADR 0021.
- After skipping several sentences the wait can be longer (5.7 s in one test),
  because each group takes longer to generate.

### Fixed

- `.gitignore` did not cover the Kokoro model folder.

## [1.9.0] - 2026-12-17

### Added

- Kokoro, a more natural voice for Spanish and English that needs no graphics
  card (354 MB, Apache 2.0). The installer offers it on computers with AVX2 and
  8 GB of RAM, measures it, and keeps it only if it takes at most half as long
  as its audio. Existing installs can add it in "Downloads and repair".
- `BasicVoice`, "Voice without a graphics card" in Settings: automatic, Kokoro
  or Piper.

### Changed

- Where Kokoro is in use, it reads what Qwen3-TTS does not. Piper is always
  installed: it reads the other languages and takes over if Kokoro fails.

### Fixed

- If the Qwen3-TTS voice stopped in the middle of a group of sentences, those
  sentences were skipped. Now they are read with the basic voice.

## [1.8.0] - 2026-12-17

### Added

- Dictionary: definitions in Spanish for Spanish words, from the Spanish
  Wiktionary (CC BY-SA 4.0, extracted by kaikki.org). Inflected forms lead to
  their base word. `DictionaryOwnLanguage` turns them off.
- Dictionary: up to three meanings, with synonyms where available, without
  opening "More meanings".
- Dictionary: click a meaning to choose it for "Save".
- `DictionaryShow`: what the word window shows when reading without
  translating (definition and translation, or only one of them).

### Changed

- When reading without a translation, the definition goes first.
- The dictionary download is 22 MB instead of 14. Existing installs can add the
  Spanish definitions (7 MB) in "Downloads and repair".

### Fixed

- More conjugated Spanish verbs find their translation.

## [1.7.2] - 2026-12-17

### Changed

- "Download and install" no longer opens the installer's wizard: Read Aloud
  closes, updates and opens again by itself. If that fails twice for a version,
  the wizard opens.
- If an update is already downloaded, "Check for updates" says so and offers
  "Restart now".

### Fixed

- An update requested by hand is applied right away and Read Aloud opens again
  on the About page. It used to wait until Settings was closed and nothing had
  played for a minute, so it looked as if it had failed.
- With "Read tables and diagrams" on, the labels of a diagram copied from a web
  page are read one by one. They were always skipped.
- Translations: each table cell is translated on its own. The cells of a row
  were translated as one sentence and got mixed up.
- Selecting only a diagram no longer reads its hidden styles, and a table
  separated by spaces is read row by row.

## [1.7.1] - 2026-12-17

### Added

- Setting "Read tables and diagrams" (Settings > Reading, `ReadTables`), off by
  default.

### Changed

- Tables, folder trees and diagrams in the selected text are skipped, in
  readings and translations. They were always read before. If the selection is
  only a table, or little else, it is still read.

### Fixed

- The hidden styles (CSS) and glued labels that come along when copying a
  diagram from a web page are no longer read, nor are `<svg>`, `<style>` and
  `<script>` blocks.

## [1.7.0] - 2026-12-17

### Added

- New Settings window: nine categories, a search box and a page for each
  language. Every option of 1.6.1 is still there.
- Downloads and repair (Settings > Models and computer): what is installed and
  how much space it takes, and each piece can be downloaded, cancelled,
  repaired or removed on its own. The basic voices cannot be removed there.
  Qwen3-TTS only shows its status and links to the guide.
- If the dictionary is missing, its window takes you to the download.

### Changed

- Automatic updates no longer download again what the person removed.
- Settings open faster the first time (about 0.32 s instead of 0.43 s on the
  test computer).

### Fixed

- Versions installed with the `.exe` read English text with the Spanish voice:
  since 1.6.0 the installer left out `config\idiomas`, the data used to
  recognize each language. A new test compares the files in `config` and `lib`
  with what the installer copies.

## [1.6.1] - 2026-12-15

### Fixed

- Translation from English to Spanish: "play" about audio or video is now
  translated as *reproducir*. The basic translator (Bergamot) often wrote
  *jugar* or *tocar* ("The audio is playing" came out as "El audio está
  jugando"). In a test of 69 sentences about audio, 27 were wrong before and
  none after. Sentences about games, sports, instruments and theatre keep
  their verb.
- In Settings and in the text panel, a click on the scroll bar above or below
  the thumb moves one page. It did nothing before.
- The help at the top of `read_aloud.ps1` listed `-Settings`; the parameter is
  `-ShowSettings`.

### Changed

- For contributors: before a push, `tools/check_terms.ps1 -Historial` checks
  only the commits that are not on origin yet (`-Completo` checks them all),
  uses the list of the main checkout from a git worktree, and warns clearly
  when there is no list.

## [1.6.0] - 2026-12-15

### Added

- The mark in the small text of a translation now follows the matching part of
  the sentence exactly, even when the word order changes (it was estimated by
  length). It uses the basic translator (Bergamot); with a large model
  (Hy-MT2) the match is carried over by comparing words. Without Bergamot for
  that pair of languages, it works as before.
- Reading with the high-quality voice: the first group of a reading takes a
  third sentence when the first two are short (under 150 characters
  together). In a simulation over ten days of real use, the player waited for
  audio 27 times instead of 81, at the cost of about one second before the
  first sound.
- Dictionary: a word that is missing for a pair of languages (for example
  Portuguese to Spanish) is now looked up through English, and each meaning
  says which English word it went through.
- German, Portuguese and Italian, as demo languages (not reviewed by native
  speakers): reading with Piper voices (German also has a lighter one),
  translation, dictionary, language detection, and units, amounts and
  abbreviations read as words. Italian is read only with the high-quality
  voice: its Piper voice made 2.47 times the word errors of a person in the
  tests (the limit is 1.75), so Settings does not offer it and the language is
  not detected until a high-quality voice is chosen. The Piper voice is still
  installed, because the high-quality voice is prepared from a sample of it.

- **Language packs, with French as the first one (demo).** Add it on the new
  Languages page of the installer (new installations only) or in Settings >
  "Idiomas y voces" > "+ Agregar idioma" (`setup.ps1 -AddLanguage fr` and
  `-RemoveLanguage fr` do the same). It brings a French Piper voice
  (`fr_FR-siwis-medium`), detection of French sentences, translation, and
  dictionary lookups with WikDict (definitions in English, from WordNet).
  Demo: no French speaker has reviewed it; its quality is checked only with
  automated tests and AI judges.
- Settings > "Idiomas y voces" (Languages and voices): each language lists its
  voices in three groups: basic (Piper, any computer), high quality (untrained
  Qwen3-TTS, needs an 8 GB NVIDIA card) and your own voices. Any voice can be
  renamed.
- `setup.ps1 -AddQwenVoice <lang>` (or the button in Settings) sets up the
  high-quality voice of a language from a sample of its Piper voice. Nothing
  is downloaded; Qwen3-TTS must already be installed.
- More than one own voice: folders in `modelos\voces\<name>` of the voice
  work folder.
- Bring your own voice (Settings > "Idiomas y voces" > "Más voces"): add a
  Piper voice (`.onnx` + `.onnx.json`) or a Qwen3-TTS voice (`ajuste.json` +
  `voz.safetensors`) you downloaded, or create one from a 10 to 30 second
  recording without training, with Read Aloud's base model or another
  Qwen3-TTS Base model you downloaded (`.safetensors` only). Also
  `setup.ps1 -ImportVoice` and `-NewVoice`.
- Settings: main language (for translation and the dictionary) and, with a
  third language, second language.
- `setup.ps1 -Languages`, `-AddLanguage`, `-RemoveLanguage` and `-UiLanguage`.
  A new installation now uses the language of the installer as the language of
  the app.
- The panel dictionary shows a translation under each English definition (the
  one at the top and those in "Más significados"), made with Bergamot. It is
  automatic and some come out odd.

### Changed

- The global "voice engine" option is gone: each language reads with the voice
  you pick for it. Saved settings keep working.
- Translation goes between the main and the second language instead of always
  between English and Spanish. With Bergamot, pairs without a direct model go
  through English.
- The dictionary also handles inflected forms and elisions of French, and
  shows Spanish names for the parts of speech it did not translate before
  (interjection, preposition, conjunction, pronoun and others).

### Fixed

- "250 ml" is read as millilitres instead of "250 machine learning", and
  "km/h", "Gb/s" and "Mb/s" are read in full instead of saying "slash" (all
  languages).
- In Spanish (and French) the minus sign is now said, so "-4 °C" no longer
  sounds like 4 degrees above zero.
- In Spanish (and French) "850,00 €" is read as "850 euros"; some voices read
  it as 850 thousand.
- In Spanish, abbreviations the voices used to spell out or garble are now
  read as words: "n.º" (número), "°C" and "°F", "kg", "km", "cm" and "mm",
  "3.er", "1.ª" and "2.º", and fractions such as "1/3 del total" or
  "1/2 taza" (dates and counters like "paso 1/3" are left alone).
- In Spanish, "$ 320" is read as "320 dólares" instead of "dólar 320";
  "US$", "COP" and "USD" amounts are read in the same order, and "$1" in code
  is not touched.

## [1.5.10] - 2026-12-08

### Added

- The panel dictionary now finds phrasal verbs and set phrases in English:
  touch `give` or `up` in "She decided to give up smoking" and the window shows
  **give up**, with the single word one click away (and the other way round).
  The phrase can be joined (`give up`, `look forward to`, `put up with`) or
  split by up to 3 words (`turn the light off`, `pick him up`); the verb is
  taken to its base form (`gave` -> `give`). The translation of the sentence
  decides which one goes first. You can also select 2 to 6 words and
  right-click inside the selection to look the whole phrase up. The right-click
  menu names the phrase too (`Look up "give up"` when you point at `up`). In a set of 94
  test cases, 42 of 47 phrasal verbs now come up first (none before), at the
  cost of 5 false positives out of 15 look-alike sentences (all with the single
  word one click away) and a lookup that takes 106-171 ms instead of 68-98 ms.

### Changed

- The dictionary window now uses one source for the whole window and says where
  it comes from: the translation of that sentence already shown in the panel
  (whichever translator made it; the original text if the word is in the
  translation) or, with no translation panel, Bergamot. Before, the top
  translation always came from Bergamot even when the panel used Hy-MT2 7B.
  When the translation does not come from the sentence the heading is now
  "First meaning in the dictionary", not "In this sentence" with a note, and
  the definition is titled "First definition in the dictionary" when it may
  belong to another meaning.
- If Hy-MT2 7B is already open, the window asks it the short question when it
  opens and puts its answer on top (the window waits for it: 0.8-1.7 s in the
  tests on screen); it never opens the model or
  takes the card from the voice. The model can contradict its own translation
  of the sentence, so when its answer is not found in it, it is also asked
  which words of that translation correspond to the word (about one second
  more, in about one lookup of four): those go on top, with its first answer
  and the sentence below. If neither is in the sentence, the heading is
  "According to Hy-MT2 7B" instead of "In this sentence". "Explain in this sentence" now updates the
  translation, the category, the definition and the highlighted meaning
  together, and shows what the dictionary had suggested.
- The dictionary remembers whether you left "More meanings" open or closed,
  for the next words and after restarting.
- A verb in the infinitive now matches its conjugated form in the translated
  sentence (`rechazar` with "rechazo"), so more translations are confirmed
  by the sentence.
- **Keyboard shortcuts of the 1.2.0 to 1.3.5 installs move to today's ones.**
  The installer never replaces an existing `config\settings.psd1`, so whoever
  installed back then still had `Ctrl+Shift+...`, unlike the documentation. A
  value in that file that is exactly the old default of that same action is now
  read as the new one (Stop `Ctrl+Alt+X`, Pause `Ctrl+Alt+P`, back and forward
  `Ctrl+Alt+,` and `Ctrl+Alt+.`, faster `Ctrl+Alt+R`, slower `Ctrl+Alt+L`). The
  file is not rewritten, any other value is kept, and what was saved from the
  settings window or set in `settings.local.psd1` wins. If the new shortcut is
  already used by another action, the old one stays. The log says what changed.
  To keep an old shortcut, set it in the settings window.

### Fixed

- The log (`daemon.log`) is written without taking the file away from the other
  threads or from a program reading it (`Get-Content -Wait`): a line is no
  longer lost when two writers meet, and a failed write is retried once.

## [1.5.9] - 2026-12-07

### Fixed

- Quitting Read Aloud ("Quit Read Aloud" in the tray, or `read_aloud.ps1 -Quit`)
  left its process running in the background almost every time: it no longer
  answered, but it kept the single-instance lock, so Read Aloud would not open
  again until that process was ended by hand. The thread that listens for
  commands was waiting for the next one in a call PowerShell cannot interrupt,
  and closing it never returned. Now that thread is woken on exit, and a thread
  that does not stop within a few seconds no longer keeps the process alive:
  Read Aloud closes in under a second (a little more if it was reading) and
  writes "Proceso residente detenido." to `daemon.log`. Restarting from the
  settings or the tray already worked and is unchanged.

## [1.5.8] - 2026-12-07

### Fixed

- At any speed other than 1x (0.9x, 1.25x...), the reading often skipped the
  first 0.4 to 0.9 s of a sentence, one or two words: Windows' media player
  jumps ahead when a file starts at another speed, about half the times. The
  word highlight followed the jump, so the reading seemed to start a few words
  late, while going back with the bar played it complete. Now, at another
  speed, each sentence starts muted for an instant, goes back to its beginning
  once the speed is applied, and plays whole; the next sentence is prepared
  the same way while the current one plays, so the change between sentences
  is still immediate. At 1x nothing changes.

## [1.5.6] - 2026-12-06

### Changed

- The player can be made narrower, down to about 360 px at 100 %: the position
  bar shrinks first; then the bar takes two rows (position and time above, the
  buttons below); and at the narrowest, copy translation, subtitles, settings and
  the pin move into a `...` menu. Drag its left or right side, with the text
  panel open or closed. The width is that of the whole player and is remembered
  (a width saved for the text panel in an earlier version now applies to the
  player as well).
- The settings window now hides by itself when it loses focus: a click on the
  player or anywhere outside it, or switching to another program. `Esc`, the
  close button and the gear still close it, and it stays open while one of its
  own dialogs is on screen (the file for Anki, the questions about updating or
  resetting).

### Fixed

- Two Read Aloud copies running at the same time (for example a test copy next
  to the installed one) wrote their audio files with the same names in `tmp`,
  so one could take the other's file away. The file names now include the
  process id. And if a pause cannot be added because another process has the
  audio file open, it is skipped instead of failing the reading.

- On a computer whose user folder has an accented letter or an ñ (or any other
  non-ASCII character), the installation ended with "The voice test did not
  produce audio" and Read Aloud could not read at all: `piper.exe` 2023.11.14-2
  cannot open its voice or its `espeak-ng-data` through such a path. It now
  gets the path relative to its own folder; plain ASCII paths are unchanged.
- When the voice test fails, the installer now says that the test failed (not
  that the download did), with the voice, the cause and what `piper.exe` or
  Windows reported, in the language of the wizard. `setup.log` also records the
  exit code and the last line `piper.exe` wrote.
- If the engine was already installed and the voice test fails, `setup.ps1`
  now installs the engine again once: "Install or repair the voices" used to
  leave a damaged engine as it was.

## [1.5.5] - 2026-12-01

### Fixed

- The installer of 1.5.4 was built from the `v1.5.4` branch instead of the
  `v1.5.4` tag (both have the same name), so an installed 1.5.4 said
  `1.5.4-dev` in About and "Update automatically" saw the 1.5.4 release as
  newer and reinstalled it (twice at most). The release workflow now checks
  out `refs/tags/<tag>` and stops if `VERSION` does not match the tag.
- After updating itself, Read Aloud opened again before the installer had
  finished setting up the voices, translation and dictionary (Inno Setup runs
  `[Run]` before the post-install step). It now opens again at the very end.
- If another Read Aloud from a different folder (another copy or an older
  installation) is already open, the new one cannot start and the old version
  stays on screen. Read Aloud now says so, with that folder and how to close
  it, instead of exiting without a word. This is the likely cause of an
  update from 1.3.5 that seemed to keep the old panel without translation.

## [1.5.4] - 2026-12-01

Read Aloud updates itself.

### Added

- Settings, About, "Update automatically" (on by default). When Read Aloud
  starts, and once a day, it looks for a new version on GitHub. If there is
  one, it downloads the installer, checks its SHA-256 sum and installs it
  when nothing is being read (nothing playing, no translation in progress,
  the settings closed, one minute since the last sound): Read Aloud closes,
  updates without windows and opens again by itself. Settings and
  pronunciation changes are kept. In a copy of the repository (a folder with
  `.git`), it runs `git pull --ff-only` on `main` instead, only if the copy
  is on `main` with no local changes or commits, and restarts. With it off,
  the earlier option shows up again: "Notify me when there is a new version"
  (`UpdateCheck`). The setting is `UpdateAuto`. The installer runs at most
  twice for the same version: if Read Aloud is still on the earlier version
  after that (a file in use, a power cut), it stops trying and only notifies,
  so a failing installation cannot close Read Aloud at every start.
- After an update, a balloon by the clock says the new version, once.
- The installer accepts `/AUTOACTUALIZAR=1`: in a silent installation it
  opens Read Aloud again when it ends.

### Changed

- In a translation, the small text of the sentence being read is now marked
  with the accent color by default also in short sentences, whole, so each
  language is easy to tell apart at a glance. Long sentences still mark the
  part being read. Settings, Translation, "Mark what is being read in the
  other version" now defaults to Always (`TranslateMarkOther = 'always'`);
  Automatic keeps the 1.5.3 behavior.
- In a copy of the repository, "Download and install" updates it with git
  instead of running the installer, which would install a second copy in
  another folder.

## [1.5.3] - 2026-12-01

The other language of a translation is marked in its own color, and only
where it helps.

### Changed

- In a translation, the small text (the original, or the translation in
  subtitles mode) is no longer highlighted like the sentence being read,
  which made it look as if everything was highlighted. It is marked with the
  accent color, without a background, and by default only where it helps:
  in long sentences and in pieces that could not be split into sentences, it
  marks the part that goes with what is being read (its sentences, or its
  pieces between commas, semicolons or colons), following the reading
  fragment by fragment and word by word. It is a proportional estimate:
  Spanish and English order words similarly, not identically. A short
  sentence is not marked: its pair is already right below it. Settings,
  Translation, "Mark what is being read in the other version": Automatic,
  Always (also short sentences, whole) or Never.

## [1.5.2] - 2026-12-01

A simpler settings panel, a user guide, and a way to restart Read Aloud.

### Added

- "Show the advanced options" (Settings, Appearance), off by default: the
  engine and performance of the custom voice, the graphics card priority,
  the translator model, where it runs and "Measure this computer" are hidden
  until it is turned on, so the panel is easier for non-technical users.
  Without them, Read Aloud keeps choosing on its own.
- "Restart Read Aloud" in the tray icon's menu and in Settings, About: it
  closes and reopens Read Aloud with the installed version, for when
  something gets stuck or after updating a copy of the repository.
- A user guide, `docs/guia.md` (in Spanish), opened from Settings, About,
  and from the tray icon's menu.
- "Create your own voice" in Settings, Voice, which opens the developer
  guide. The guide now has a step-by-step checklist to get a trained voice
  reading in Read Aloud: what the app needs in the work folder, where
  `settings.local.psd1` goes with the installer, how to check that it is in
  use, and the settings that matter for it.
- "Problems": what to do if, after updating, Read Aloud looks like the old
  version or the translation is missing.

### Fixed

- Restarting from Settings (changing the interface language or "Reset
  everything") no longer leaves a dead tray icon until the mouse passes over
  it, and writes the pending usage events first.

## [1.5.1] - 2026-12-01

Translations that are easier to follow: each sentence with its pair right
below it, a subtitles button in the player, and the word being spoken
highlighted.

### Changed

- Translations are shown sentence by sentence: each translated sentence in
  large type with its original in small type right below it (in subtitles
  mode, the original above and its translation below), both highlighted at
  the same time. Before, the whole translated paragraph went above and the
  whole original below. The translation itself does not change: Bergamot
  gets one sentence at a time (it translated sentence by sentence inside
  anyway, so each sentence always has its pair), and Hy-MT2 still gets the
  whole paragraph, for the context, and its translation is split into
  sentences. When Hy-MT2 joins or splits sentences and the counts do not
  match, that piece is shown whole with its original sentences below.

### Added

- A subtitles button in the player while a translation is read. It changes
  the same setting as Settings, Translation, and the reading continues in
  the other mode from the sentence it was on; the sentences before it stay
  in the panel, already read, and what was already translated is not
  translated again.
- The word being spoken is highlighted a bit more inside its sentence, in
  readings and translations (Settings, Appearance, "Highlight the word being
  read", on by default). Piper and the custom voice do not report when each
  word sounds, so it is estimated from the length of the sentence's audio:
  it can be a word ahead or behind.

## [1.5.0] - 2026-11-30

An offline dictionary in the text panel, a subtitles mode for translations,
and an installer and voices that adapt to slower computers.

### Added

- A dictionary in the text panel: Ctrl+click a word, or right-click it and
  choose "Look up", and a small window shows its pronunciation, the
  translation that fits its sentence, the English definition, "Listen",
  "Save" (a row in `Documents\Read Aloud\palabras_anki.csv` to import into
  Anki) and "More meanings", with the other senses by part of speech. It
  works with English and Spanish words, offline. With Hy-MT2 7B and an
  NVIDIA card, "Explain in this sentence" asks the model, which opens only
  for this, and "More meanings" starts collapsed, as in DeepL. Without the
  7B (the 1.8B was often wrong), "More meanings" starts open, with the
  translation chosen for the sentence highlighted in its sense. The window
  opens above the player, in line with the word. It can be turned off in
  Settings, Translation.
- Subtitles mode replaces practice mode: it reads the original with the
  voice of its language, in both directions, and shows the translation
  below sentence by sentence, highlighting the translated sentence at the
  same time as the one being read. If practice mode was on, it stays on.
  The original starts right away, without waiting for the translator to
  load.
- In "More meanings", the English examples of the definitions are also
  shown translated (with Bergamot, after the window opens, so it does not
  wait for them).
- Settings, Translation: the file for Anki, with "Change..." and "Open the
  folder". Settings, About: what Read Aloud is made with and its licenses,
  and a button that opens NOTICE, which now also lists the translation
  components (translateLocally, the Bergamot models, llama.cpp and Hy-MT2).
- Two settings: close the player when a reading ends, and when a
  translation ends (off by default, as before). A pin next to the X of the
  player changes the one of the mode on screen; pinned means "keep open",
  and its tooltip says which mode it applies to.
- The label at the left of the player shows the mode instead of the
  language: "Reading · auto" (or the forced language, "Reading · EN", or the
  only language with a voice) and "Translation · auto › ES" (the source
  language is detected).
- After a minimum of use (20 readings on 3 different days), a one-time
  notice in the notification area offers to support the project with a star
  on GitHub; clicking it opens the repository page. It never appears again
  and sends nothing (`read_aloud_piper\runtime\apoyo.json`).
- The offline dictionary data: Open English WordNet 2025 for English definitions and WikDict
  English-Spanish and Spanish-English for translations, about 15 MB to
  download and 50 MB installed. `setup.ps1` installs it by default
  (`-SkipDictionary` leaves it out, `-OnlyDictionary` installs only it),
  checks the SHA-256 of each file and downloads a Spanish-English reverse
  index, already built (0.9 MB); it builds the index on the computer only if
  that download fails (20 seconds, several minutes on a slow computer). The
  installer has a "Dictionary" task, checked, and removes it when
  uninstalling. The files are listed by language and language pair in
  `config/idiomas.psd1`; `tools/armar_indice_inverso.ps1` builds the index
  for a new copy of WikDict.
- Voices that fit the computer. `setup.ps1` measures how long each Piper
  voice takes to make its audio compared with how long the audio lasts. If a
  high-quality voice is slower than its audio (the English one took 4 to 8
  times as long on a slow test computer, so reading waited up to a minute
  between sentences), it installs the lighter voice of that language
  (`en_US-lessac-medium`, new in the catalog), measures it and uses it,
  unless a voice was already chosen in Settings. "Measure this computer" now
  measures the voices too, and its Piper figure replaces the reference one.
  Settings warns when the chosen voice is slower than its audio, with a "Use
  the faster voice" button that downloads it if needed (`setup.ps1
  -AddVoice`). The results are in `read_aloud_piper\runtime\voces_equipo.json`.
- "Preparing the audio..." in the player, in place of the progress bar, when
  the first sentence takes more than a second ("Translating..." while a
  translation has not started), and pressing the shortcut again with the
  same text while it is being prepared no longer starts it over. On a slow
  computer the same text was read three times in a row because nothing
  showed that the shortcut had worked.
- The installer runs `setup.ps1` without a console window, which made people
  wonder whether they had to do something, and shows its own progress page:
  the step ("Step 3 of 8: downloading the English voice"), the MB downloaded,
  how long the step and the whole installation have taken, and "You don't
  need to do anything; this can take several minutes". If something fails,
  the message says how to continue and why it failed. `setup.ps1
  -ProgressFile` writes that progress.
- `lib/ReadAloud.Dictionary.ps1`: looking a word up, with the translation
  that fits its sentence, definitions, irregular forms and a CSV for Anki.

### Fixed

- Since 9 November, the official Piper voices repository has retrained many
  medium voices with two-letter phonemes, and the Piper engine Read Aloud
  installs (2023.11.14-2) cannot load them: among them `es_MX-ald-medium`,
  `es_ES-davefx-medium`, `en_US-amy-medium` and `en_GB-alba-medium`.
  `setup.ps1` now downloads the voices from a fixed version of that
  repository (2 November) and checks the SHA-256 of both files of each
  voice; a copy that does not match is downloaded again. The default voices
  did not change.
- When the own voice had given up the graphics card, the reason a translator
  did not fit could read "needs 5,923 MiB and there are -4,524". It now says
  that nothing is left.
- "Install or repair the voices" in the Start menu, and the offer the reader
  makes when the voices are missing, ran `setup.ps1` without the choices
  made in the installer: they installed the basic translation and the
  dictionary even when they had been unchecked, and did not repair the high
  translation. The installer now saves those choices and `setup.ps1` uses
  them when it gets no options.
- The release workflow built an installer for every release, also for a
  data release. It now runs only for app versions (`v*` tags).
- Windows PowerShell 5.1 opened from PowerShell 7 (a PowerShell 7 terminal,
  or the installer started from one) loaded the PowerShell 7 modules, and
  `setup.ps1` stopped at its first step: "Cannot find an overload for
  ExtractToDirectory". `setup.ps1` now leaves out the PowerShell 7 module
  folders.

## [1.4.1] - 2026-11-28

An event log to see where and why a reading waits for its audio, and a
fix for long sentences that were split inside a time such as "3:30".

### Added

- An event log, `read_aloud_piper\runtime\eventos_YYYY-MM.jsonl`, one JSON
  line per event and one file per month, kept for `EventLogMonths` (12). It
  records each reading (how it arrived, language, length, voices, speed,
  whether the laptop was on battery and the Windows power mode), each
  sentence's audio (engine, group, real against estimated length, how much
  margin it had), each group the voice generated (when it was sent, how long
  it took, whether its reading had already been replaced, why Piper read it
  instead of the own voice), each wait, each control used (pause, jumps and
  where from, speed, text panel), each translation (direction, translator,
  sentences) and how each reading ended. Sentences are stored as traits
  (characters, words, digits, acronyms, commas), not words;
  `EventLogText = $true` stores the text too, except for translations, whose
  text is never written to disk. `EventLog = $false` turns it off.
- `lib/servidor_qwen.py` returns, with the first path of each group, the
  group's measurements: time, audio, factor, repeated sentences, trimmed
  silence, CPU load, GPU memory used by other programs and an `nvidia-smi`
  sample (utilization, temperature, clock, power, performance state).
  `qwen.log` adds the group name, the CPU load and the GPU clock to each line.
- `tools/resumen_eventos.ps1` summarizes the event log by day, lists each
  wait with the group that caused it (`-Esperas`) and applies the rule from
  pull request #8 for smaller groups or falling back to Piper.

### Fixed

- A long sentence was split at the colon of a time or a ratio, so "son las
  3:30 en la sede" became "... son las 3:" and "30 en la sede", and the voice
  read "3", paused with a falling, end-of-sentence tone and then read "30".
  The same could happen at the dash of a range ("1990–2000"). A colon,
  semicolon, comma or dash between two digits is no longer a place to split
  (3:30, 10:45, 1:2, 2,5, 1990–2000); decimal commas and thousands dots
  (3,5, 1.000) were already kept whole and now have tests.

## [1.4.0] - 2026-11-28

Quick offline translation between English and Spanish, read aloud with the
voice of the other language, and audio that is kept for a few minutes so
reading the same text again does not generate it again.

### Added

- `Ctrl+Alt+T` translates the selected text without a connection and reads
  the translation aloud with the voice of the other language. The direction
  comes from the language detection the app already had. The player has a
  "Translate what is being read" button, and `read_aloud.ps1 -Translate`
  translates the clipboard from the console.
- Two levels of translation, opened by the resident process only when they
  are needed and closed after `TranslateIdleMinutes` (10):
  - Basic: Bergamot through `translateLocally`, about 112 MB, installed by
    default. A sentence takes about 0.01 s.
  - High: Hy-MT2 1.8B on the processor (1.17 GB), or Hy-MT2 7B on an NVIDIA
    card with 8 GB or more (4.6 GB), through the Vulkan build of llama.cpp.
    More natural, one or two seconds slower.
- With the language models, the first sentence is translated alone and the
  rest paragraph by paragraph, so the reading starts while the panel is still
  filling in. On an RTX 5070 Laptop with an i7-14650HX, the first sound came
  3.1 s after the shortcut, including loading the model. The panel shows the
  translation large and the original small below it; clicking a sentence
  reads from there. "Copy the translation" and an "EN › ES" label. Practice
  mode reads the English original and shows the translation below.
- "Automatic" quality picks the combination of voice, translator and place
  (processor or card) with the best score among those that fit: translation
  quality, voice quality (own voice 5, Piper 2.5), minus 0.3 per second of
  first sound above 1 s and 2 per voice slowdown. Before loading a model it
  checks the memory: on the card, the free memory minus what the own voice
  takes while reading must cover the model, its cache, 400 MiB and a 600 MiB
  margin; on the processor, 1.25 times the file plus 1.5 GB. If it does not
  fit, the next lighter one is used and `daemon.log` says why.
- Graphics card priority (Automatic, Own voice, Translator). With Translator,
  the own voice gives up the card between two groups and Piper reads; it comes
  back by itself after 15 minutes without translating (this can be turned
  off), never in the middle of a reading. The player shows "Back now", and the
  tray has "Back to my own voice".
- A TRANSLATION section in Settings: on or off, quality, priority, going back
  to the own voice and after how long, practice mode and, in the advanced
  settings, the model and where it runs. It shows only what this computer can
  use. "Measure this computer" times each translator that fits and saves
  `runtime\perfil_equipo.json`.
- Audio is kept: the WAV of every sentence is saved in `tmp\cache` for
  `AudioCacheMinutes` (10), up to `AudioCacheMB` (300), keyed by the engine
  that really generated it, the voice, the language, the text and the settings
  that change the sound. Reading the same text again copies it instead of
  generating it: the start went from 0.35-0.40 s to 0.05 s. Translations are
  kept only in the memory of the resident process, so their text is never
  written to disk.
- `setup.ps1` installs the basic translation by default; `-TranslationHigh`
  and `-Translation7B` add the others, `-SkipTranslation` and
  `-OnlyTranslation` leave it out or install only it, and `-LocalSource`
  installs from a folder without a connection. Every file is downloaded from
  its origin and checked against a fixed SHA-256 before it is placed; a file
  that does not match is not installed. If the translation fails, reading
  still works and setup exits with code 2. Without parameters it also repairs
  what was already installed.
- The installer shows each part with its size and license: the basic level
  checked; the high level checked with 12 GB of RAM and AVX2, or unchecked
  with the reason; the 7B model offered with an NVIDIA card of 8 GB or more;
  and "Measure this computer" unchecked. Uninstalling removes the models,
  `HKCU\Software\translateLocally` and `%APPDATA%\translateLocally`.
- `docs/traduccion.md`, including how to add TranslateGemma by hand, and
  ADR 0016 with the measurements behind these choices.

### Changed

- The own voice (Qwen) releases the card memory PyTorch keeps after each group
  (`torch.cuda.empty_cache()`): it went from 5.0 GB at rest to 7.0 GB after
  reading, which is the room a translator or another program needs. The
  speed factor is the same.
- With `--reserva`, `lib/servidor_qwen.py` does not count Read Aloud's own
  translator on the card as another program, so the own voice does not give
  up the card because of it.
- `parar_read_aloud.ps1` also closes the translators of its folder.
- Every default shortcut is now `Ctrl+Alt` and a key: `Ctrl+Alt+X` stops,
  `Ctrl+Alt+P` pauses or resumes, `Ctrl+Alt+,` and `.` skip back and forward,
  and `Ctrl+Alt+R` and `L` make it faster or slower (`Ctrl+Alt+V` still
  reads). Shortcuts you changed in Settings stay as they are.
- On Spanish keyboards `Ctrl+Alt` is `AltGr`. A `Ctrl+Alt` shortcut that types
  a character with `AltGr` on any installed keyboard layout (`Ctrl+Alt+Q` is
  the `@` on a Latin American keyboard) is no longer enabled, so it cannot
  take that character away in every program. Settings and the tray say which
  character it types.

### Fixed

- After a reading was stopped, the voice thread still finished the sentences
  left in its queue, and those WAV files stayed in `tmp` until the clean-up
  at start-up (6 hours). They are now deleted at once; their audio is already
  kept in `tmp\cache`.

## [1.3.5] - 2026-11-26

Fewer long pauses between sentences, and sliders in the settings panel that go
where you click.

### Added

- `daemon.log` records every time the player has to wait for audio that is not
  ready yet (the fragment, the seconds, the engine and how many sentences were
  in its group), and a summary when a reading ends or is stopped. `qwen.log`
  adds to each group the seconds of audio it produced and the factor
  (generation time divided by audio time: above 1, the group takes longer to
  generate than to play). `tools/resumen_esperas.ps1` summarizes both by day.

### Fixed

- Text was split into sentences at every period followed by a space, so
  "3.30 p. m. con el Sr. López" or "The U.S. team met Mr. Smith" were read as
  several audio chunks, each with its own silence (about 0.46 s) and a falling,
  end-of-sentence tone; "The U.S. team met Mr." was even read with the Spanish
  voice. A sentence no longer ends when the next word starts in lowercase,
  after common Spanish and English abbreviations (Sr., Dra., Lic., pág.,
  p. ej., EE. UU., a. m., Mr., Mrs., vs., e.g., i.e., U.S. and others), after
  single initials ("J. K.") or after "No." or an English month before a number.
  "etc." before a capital letter still ends the sentence.
- The own voice (Qwen) sometimes went silent for almost a second in the middle
  of a sentence, longer than the pause between two sentences. Silences inside a
  sentence are now capped at 0.3 s, chosen by ear (`--pausa-maxima` in
  `lib/servidor_qwen.py`); the speech around them and the edges are not
  touched.
- Clicking the track of a slider in the settings panel moved it by a large
  step instead of to the clicked point: "Pause between sentences" (0 to 1 s)
  jumped to one end, and "Pause between paragraphs" went up 1 s and back down
  on the next click. The six sliders now go to the clicked point and can be
  dragged from there; Page Up and Page Down move a tenth of the range.
- Running `parar_read_aloud.ps1` by hand without `-Root` in Windows PowerShell
  5.1 failed with "The path is not of a legal form" and went on with an empty
  folder: it matched the resident process and the own voice server of any
  folder, not only its own. It now uses its own folder. The installer, the
  uninstaller and `setup.ps1` always pass `-Root` and were not affected.

## [1.3.4] - 2026-11-10

Documentation only: the app is the same as in 1.3.3.

### Changed

- The three screenshots of the settings panel in the README had different
  margins and a fixed width that did not fit on the GitHub page, so the third
  one wrapped to a new line. They now have the same size and take a third of
  the width each, side by side, also on narrow screens.

## [1.3.3] - 2026-11-10

### Fixed

- Changing a voice setting reloaded every voice process, including the own voice
  (Qwen), which takes 15 to 60 s to load: choosing the engine it already had, or
  changing a Piper voice, left the own voice reloading and the next readings
  went to Piper meanwhile. Now only what changed is reloaded: Piper when its
  voice or the sentence pause change, Qwen when the pause or the performance
  mode change; switching every language to Piper closes Qwen to free the card,
  and switching back loads it.

## [1.3.2] - 2026-11-08

The engine could be left half-installed when Piper was still running.

### Fixed

- Installing or repairing the voices failed with "Access denied" on
  `espeak-ng.dll` when a `piper.exe` was still alive (a child of the resident
  process, or an orphan from an earlier install): Windows does not let you
  overwrite a DLL that a process has loaded, and the engine was left without
  `espeak-ng-data`. Found from the `setup.log` of a real install.
  - `setup.ps1` closes the `piper.exe` of its own folder, extracts the engine to a
    temporary folder and only then replaces `bin/piper` in one move, putting the
    old one back if that fails. It never leaves a half-installed engine.
  - The installer and the uninstaller close the resident process, the voice
    server and any `piper.exe` of the installation folder before replacing or
    deleting files (new `parar_read_aloud.ps1`; it only touches processes of that
    folder, never another copy or another program that uses Piper).
  - The uninstaller retries and warns if some file was still in use.

## [1.3.1] - 2026-11-07

Installations that end without a voice, and updates that keep what is yours.

### Fixed

- A fresh install could end with no voice engine and no voice models when the
  download of `setup.ps1` failed (the window closed by itself and the installer
  went on as if nothing had happened). Now each download is retried three times
  with the system proxy, the error says which file failed and what to check,
  the installer warns you and explains how to retry, everything is written to
  `read_aloud_piper/runtime/setup.log`, and Read Aloud itself offers to
  download the missing engine or voice when it opens.
- Piper needs the Microsoft Visual C++ Redistributable: `setup.ps1` checks for
  it and, if missing, downloads Microsoft's installer, verifies its signature
  and runs it.

### Added

- "Tell me when there is a new version" (on by default, in Settings > About):
  one query to GitHub a day (and when Read Aloud opens), only a notice in the
  tray; it installs nothing without your confirmation and sends none of your
  data.

### Changed

- Updating keeps `config/settings.psd1` (it is edited by hand) and leaves a copy
  of the replaced factory dictionaries in `copia_de_config_anterior`. Settings,
  your dictionary and `settings.local.psd1` were already untouched.
- Uninstalling also removes the configuration copy, and the settings
  and dictionary if you choose not to keep them.

## [1.3.0] - 2026-11-07

Fixes found while testing 1.2 and new screenshots.

### Fixed

- The volume fader follows the mouse when you press on the track and keep
  dragging (before, only dragging the knob itself worked).
- Shortcuts with `[` or `]` (or any key that needs Shift or AltGr to type on
  your keyboard layout) are registered with the modifiers that layout needs, so
  they match what you press on Latin American and other non-US keyboards.
- The SHA-256 check of an update no longer depends on `Get-FileHash`, which
  fails in a process started from a PowerShell 7 terminal ("Download and
  install" in the settings). Checked end to end against the real release.
- The release workflow uses the Inno Setup that the Windows runner already has
  (1.2.0 first failed trying to downgrade it).

### Changed

- New screenshots of the player, the text panel and the settings (appearance,
  pronunciation, shortcuts and About), and an updated README: the tray icon,
  the installer and the desktop shortcut, shortcuts recorded from the settings
  and settings that no longer need a restart.

## [1.2.0] - 2026-11-07

Read Aloud for anyone: no AutoHotkey, an installer, and everything adjustable
from the settings panel.

### Added

- Keyboard shortcuts handled by the resident process itself (no AutoHotkey),
  with a tray icon ("Quit Read Aloud", settings). Reading is now `Ctrl+Alt+V`
  (it keeps the feel of pasting and leaves `Ctrl+Shift+V`, paste without
  formatting, alone). Shortcuts are recorded from the settings panel (click one
  and press the new combination), checked for duplicates, reserved
  combinations and other programs, and applied at once.
- Windows installer (`ReadAloud-Setup-<version>.exe`, Inno Setup), per user and
  without administrator rights, built by CI on every release together with its
  `.sha256`. Start menu shortcuts (settings, close, install or repair the
  voices, uninstall), an optional desktop shortcut that opens the settings
  without reading anything, and optional start with Windows. Uninstalling asks
  whether to keep your settings and dictionary.
- Settings panel: theme (like Windows, dark, light) and eight accent colors
  applied instantly; interface in English and Spanish (`Language`); a
  pronunciation section listing the whole dictionary, by text language and by
  voice (Piper or the own voice), with search, test, save and remove; keyboard
  shortcuts; "About" with version and contact, "Copy diagnostics" and "Check for
  updates" (queries GitHub only when pressed, verifies the SHA-256 of the
  installer and opens it only if you confirm); choice between reading with
  Piper or waiting while the own voice is still loading.
- English pronunciation dictionary (`config/terms_en.tsv`) and a user
  dictionary per language that updates do not touch.
- Accessibility: names for screen readers on every control and a visible
  keyboard focus.
- Issue templates, `-Quit` and `-ShowSettings` options in `read_aloud.ps1`, and
  log rotation (`daemon.log`, `qwen.log`).

### Changed

- No setting asks for a restart any more: voice, engine, performance and
  sentence pause reload the voice processes in place, and shortcuts and colors
  apply instantly. Only changing the interface language restarts the reader.
- An error in a window handler no longer closes the resident process silently:
  it is written to `daemon.log`.

### Removed

- `read_aloud_hotkey.ahk` and the AutoHotkey requirement. `install_startup.ps1`
  removes the old shortcut and script if it finds them.

### Fixed

- The dictionary merge dropped almost every word when a term was called
  `keys` or `values` (they shadowed the hashtable properties).

## [1.1.0] - 2026-11-07

Fluidity and control of the player.

### Added

- Seek to any point of the reading, even one that is not generated yet: the
  target chunk is generated first. Previous and next sentence (`prev`,
  `next` commands). The remaining time is estimated from the speech rate
  measured so far.
- Volume control: a vertical fader above the volume button (drag, click on
  the track, or mouse wheel in 5 % steps; `louder` and `quieter` commands).
  The level is remembered and only affects Read Aloud, not Windows.
- Per-engine pronunciation dictionary: `config/terms_es.tsv` accepts an
  optional third column with the spelling for the custom voice. GitHub is
  read as "Guit jab" by Piper and "Guit jap" by the custom voice.
- Setting `QwenLoadWaitSeconds`: if a reading arrives while the custom voice
  is still loading (15 to 50 s), it starts with Piper and switches to the
  custom voice as soon as it is ready, instead of staying silent.
- `FirstChunkChars`, `MaxChunkChars` and `QwenBatchChars` settings, and
  tests for the player logic (`lib/ReadAloud.Player.ps1`).
- README: "Support the project" and "Feedback and contact" sections.

### Changed

- Folder trees, bullet lists, tables and long sentences are split into
  chunks that grow progressively, equal for Piper and the custom voice. The
  voice no longer reads tree lines, code quotes or table bars.
  Measured with the custom voice: no long waits in the middle of a folder
  tree (25.2 s before), and 4.4 s to the first audio on long bullets (9.5 s
  before).
- A single high-quality English voice: the panel and `setup.ps1` no longer
  offer the medium one.

### Fixed

- The clock showed one extra minute from the second 30 of each minute (0:45
  as 1:45).
- The custom voice server ignores a BOM at the start of a line.

## [1.0.0] - 2026-11-03

First public version.

### Added

#### Reading with shortcuts

- `Ctrl+Shift+V` reads the selected text in any program; `Ctrl+Shift+Q`
  stops, `Ctrl+Shift+Space` pauses or resumes, `Ctrl+Shift+,` and `.` skip
  back and forward, and `Ctrl+Shift+]` and `[` change the speed
  (AutoHotkey v2).
- The same from the console with `read_aloud.ps1`: `-InputText`, `-Stop`,
  `-Toggle`, `-Language`, `-ListVoices`, `-Diagnose`, `-Direct` (without the
  resident process) and `-ShowPlan`, which shows how the text will be split
  and with which voice, without playing it.
- `setup.ps1` downloads Piper and the voices into the repository folder, and
  `install_startup.ps1` starts the shortcuts and the engine at sign-in. No
  administrator rights needed.
- Windows SAPI voices as a fallback when Piper or its voice is missing.

#### Language per sentence and pronunciation dictionary

- Each sentence picks Spanish or English from its stop words, spelling and
  morphology, with scores normalized by length; adjacent sentences in the
  same language are read together, and a voice switch needs a clear sentence
  of at least five words.
- A dictionary of 250 terms (`config/terms_es.tsv`) rewrites English words
  inside Spanish text with Spanish spelling, longest terms first and in a
  single pass.
- Units read in full, in singular or plural (`45 s`, `8 GB`, `los MB`),
  `ML` as "machine learning" or as letters, arrows and path slashes spoken.
- The text is read as headings, paragraphs, table rows and bullets, and each
  kind of block gets its own pause.

#### Floating player with text panel and settings

- A small bar that stays on top while reading, with pause, skip, a speed
  menu from 0.5x to 2x (also with the mouse wheel), a seek bar and position;
  translucent when idle and closed when the reading ends.
- A text panel with the current sentence highlighted and what was already
  read dimmed: clicking a sentence jumps to it, the text can be copied, and
  the window resizes from any side and moves with its tab.
- A settings panel for opacity, size, font, the panel on show, the engine,
  the Piper voices, performance (voice always loaded or freed when idle),
  skip seconds, fallback language and the pause between sentences.
  Settings layer as defaults, `config/settings.psd1`,
  `config/settings.local.psd1` (ignored by Git) and the panel.

#### Resident process

- `read_aloud_daemon.ps1` stays in the background with one `piper.exe` per
  language and its model already loaded; the shortcut writes to a one-way
  named pipe instead of starting PowerShell. A command is accepted in 20 to
  80 ms and the first sentence is synthesized in 60 to 200 ms.
- Sentence-by-sentence streaming: the first sentence plays as soon as it is
  ready, the next ones are generated meanwhile, and two players hand over
  without a gap; block pauses are appended to the audio as silence.
- A named mutex keeps a single instance. When idle it waits for events, and
  the window timer slows down: about 16 ms of CPU every 20 s.

#### Custom voice (optional)

- A documented pipeline (`voz_personalizada/`, `docs/voz-personalizada.md`)
  that extracts one speaker from recordings where several people talk:
  voice separation, transcription with Whisper large-v3 and Qwen3-ASR, word
  alignment, speaker recognition with WavLM, quality scoring, review pages
  and the final selection. `voz.toml` adapts it to any voice.
- LoRA fine-tuning of Qwen3-TTS 12Hz 1.7B Base, with three bugs of the
  official recipe fixed, and a blind vote to choose between candidates.
- Real-time reading on an 8 GB card: LoRA merged into the weights, the code
  predictor replayed as a CUDA graph and sentences generated in batches,
  from 3.76 to 0.34 times the audio length.
- The `auto` engine uses the custom voice when it is installed and the
  NVIDIA card has at least 7 GB, falls back to Piper while another job uses
  the card, and reloads the voice when the card is free.
- Locked Python environments (`pyproject.toml` and `uv.lock`), and 15
  architecture decision records in `docs/adr/`.

#### Tests and CI

- 157 Pester tests for the text logic, the settings layers, the engine
  choice, WAV handling and file encodings, plus reference reading plans for
  sample texts and a smoke test of `-ShowPlan`. They run on Windows
  PowerShell 5.1 and PowerShell 7.
- pre-commit with gitleaks, ruff, PSScriptAnalyzer and a check for terms
  that must not be published.
- GitHub Actions running Pester, PSScriptAnalyzer, ruff and gitleaks over the
  whole history, with every action pinned to a commit.

[Unreleased]: https://github.com/DuqueOM/read_aloud/compare/v1.10.3...HEAD
[1.10.3]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.10.3
[1.10.2]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.10.2
[1.10.1]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.10.1
[1.10.0]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.10.0
[1.9.0]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.9.0
[1.8.0]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.8.0
[1.7.2]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.7.2
[1.7.1]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.7.1
[1.7.0]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.7.0
[1.6.1]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.6.1
[1.6.0]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.6.0
[1.5.10]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.5.10
[1.5.9]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.5.9
[1.5.8]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.5.8
[1.5.6]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.5.6
[1.5.5]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.5.5
[1.5.4]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.5.4
[1.5.3]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.5.3
[1.5.2]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.5.2
[1.5.1]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.5.1
[1.5.0]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.5.0
[1.4.1]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.4.1
[1.4.0]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.4.0
[1.3.5]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.3.5
[1.3.4]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.3.4
[1.3.3]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.3.3
[1.3.2]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.3.2
[1.3.1]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.3.1
[1.3.0]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.3.0
[1.2.0]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.2.0
[1.1.0]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.1.0
[1.0.0]: https://github.com/DuqueOM/read_aloud/releases/tag/v1.0.0
