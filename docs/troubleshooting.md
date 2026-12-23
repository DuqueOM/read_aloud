# Troubleshooting

[User guide](guide.md) · [Settings](settings.md) · [Languages and voices](languages.md) · [Translation](translation.md) · [Español](problemas.md)

First of all:

```powershell
.\read_aloud.ps1 -Diagnose
```

It checks the engine, the voices, the dictionary, the settings and whether the
resident process is alive. If you used the installer, **Copy diagnostics** in
Settings, About, gives you the same kind of information. The log is in
`read_aloud_piper\runtime\daemon.log`.

## I installed Yomika-Voice and it has no voice

If the installer could not download the voices (no internet, a firewall, an
antivirus, a proxy), Yomika-Voice says so when it opens and offers to download
them. "Install or repair the voices" in the Start menu does the same, shows the
progress and can be repeated safely: what is already there is not downloaded
again.

If it keeps failing, `read_aloud_piper\runtime\setup.log` says which file could
not be downloaded and why. It needs access to `github.com` (the engine, the
translators and the dictionary), `huggingface.co` (the voices and the language
models), `storage.googleapis.com` (the basic translation of each language) and
`en-word.net` (the definitions).

If Piper is downloaded but does not start, Microsoft's Visual C++ Redistributable
is usually missing. `setup.ps1` detects it and installs it (Windows asks for
administrator permission once). By hand:
https://aka.ms/vs/17/release/vc_redist.x64.exe.

If `setup.log` says access was denied when replacing `espeak-ng.dll` or another
file in `bin\piper`, a `piper.exe` was still open. Exit Yomika-Voice from the tray
icon, run `Get-Process piper | Stop-Process -Force` in PowerShell and open
"Install or repair the voices" again.

## The installation says the voice test failed

In that step Yomika-Voice generates a sentence with the voice it has just
installed. Known causes:

- An incomplete or damaged voice engine. It is reinstalled by itself, once.
- An antivirus that blocks `piper.exe`. Check its protection history.
- The Visual C++ Redistributable is missing (the link is in the section above).
- In version 1.5.5 and earlier, an installation folder with accents or other
  non-English letters.

If it is none of these, open an issue with the lines of `setup.log` that say
`Carpeta destino` and `la prueba no genero audio`. The file is in
`%LOCALAPPDATA%\Programs\Yomika-Voice\read_aloud_piper\runtime\setup.log`.

## After updating it looks the same, or the translation is missing

1. Restart Yomika-Voice: tray icon menu, "Restart Yomika-Voice" (or Settings,
   About). If the menu does not have that option, the previous version is still
   open: exit it and open Yomika-Voice from the Start menu.
2. Check the version in Settings, About.
3. If the translation or the dictionary is missing: Settings, Models and
   computer, **Downloads and repair**. If something installed fails, use the
   check there.
4. If nothing changes, uninstall and install again. When uninstalling you can
   keep your settings and your pronunciation changes.

If it happens to you, open an issue with **Copy diagnostics** (Settings, About).

## Nothing plays when I press the shortcut

**Check that Yomika-Voice is running.** Look for its icon (a Y with sound waves)
in the system tray, next to the clock, including the hidden icons. If it is not
there, open **Yomika-Voice** from the desktop or the Start menu. From the
repository:

```powershell
powershell -File .\read_aloud_daemon.ps1
```

**Check that the shortcut is free.** If another program already has `Ctrl+Alt+V`,
Yomika-Voice says so with a balloon when it starts and writes it in `daemon.log`
("no disponible: in-use"). Try `.\read_aloud.ps1` from the console: if that
plays, the problem is the shortcut. Change it in Settings, Keyboard shortcuts.

## It starts reading and stops

Check the log. Most likely the Piper process crashed; the resident process
starts it again for the next chunk, but the current one is lost.

If it happens with a specific text, look at it with `.\read_aloud.ps1 -ShowPlan`.
A very long sentence without periods is hard to split; adding a period helps.

## At another speed it starts a few words late

Up to version 1.5.6, at a speed other than 1x, the Windows player sometimes
skipped the first 0.4 to 0.9 s of each sentence. It no longer happens. If you
have an earlier version, update or read at 1x.

## It reads English with a Spanish accent

**The English voice is missing.** The diagnostics show it in red. Install it with
`.\setup.ps1` or in Settings, Languages and voices.

**The text was not detected as English.** Look at it with
`.\read_aloud.ps1 -ShowPlan`. Sentences of fewer than five words are read in the
language of the previous sentence on purpose, so the voice does not jump all the
time. To force a language, use `-Language English`.

## A language I added is not read, or is read with another voice

French, German, Portuguese and Italian are demos: no speaker has reviewed them.
`.\read_aloud.ps1 -ShowPlan` shows the language of each part.

- **Italian is not read with Piper.** Only with the high-quality voice, which
  needs an 8 GB NVIDIA card. Set it up and choose it in Settings, Languages and
  voices. The reason is in [languages.md](languages.md#more-languages-demo).
- **Sentences of fewer than five words** stay in the language of the previous
  one. To force it: `-Language fr` (or `de`, `pt`, `it`).
- **The voice is missing.** Settings, Languages and voices, says so next to the
  language. Download it again with `.\setup.ps1 -AddLanguage fr` or with "Install
  or repair the voices" in the Start menu.

## The high-quality voice is disabled or does not appear

It is Qwen3-TTS. It needs an 8 GB NVIDIA card and Qwen3-TTS installed, which the
app does not download by itself (see
[Create your own voice](voz-personalizada.md#1-instalar), in Spanish, option
`-SoloLectura`, about 9 GB). With both, **Set up the high-quality voice** in each
language prepares it in a few minutes. Below the voices, Settings says what is
missing. Meanwhile the basic voice reads.

## The dictionary is missing, or does not find a word

**It is not installed.** The button in that window opens **Downloads and
repair**, where you can download it (22 MB). In the console,
`.\setup.ps1 -Component dictionary`.

**It does not find the word.** In the demo languages, one in five or six words is
missing, and their definitions are those of the English word. Spanish and English
have their own definitions.

## A technical term sounds wrong

Change it in Settings, **Pronunciation**: find the word, write how it is said,
test it and save it. It applies from the next reading. The table of sounds is in
[languages.md](languages.md#how-to-add-a-term).

## It reads the original instead of the translation

The translation changed a figure, lost a negation or left something out, so it
was not read. What is checked and how to change it is in
[translation.md](translation.md#when-a-translation-is-uncertain).

## It plays twice

It should not happen: a new order replaces the previous one, and an identical
text received within a second and a half is ignored.

If it does, there are two resident processes. Close them all; the next reading
starts only one:

```powershell
. .\lib\ReadAloud.Core.ps1
Send-ReadAloudCommand -PipeName 'read_aloud_pipe' -Command @{ cmd = 'quit' }
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like '*-File*read_aloud_daemon.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId }
```

## The player window is in the way

Drag it wherever you like; it remembers the position. To remove it, set
`ShowPlayer = $false` in the [settings file](settings.md): the pause and skip
shortcuts still work without it.

## PowerShell does not let me run the scripts

It is the Windows execution policy. Call them like this:

```powershell
powershell -ExecutionPolicy Bypass -File .\setup.ps1
```

Or allow the scripts of your user permanently:

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

## setup.ps1 downloads nothing

It is usually a corporate proxy or the antivirus blocking the connection. You can
download the files by hand and put them in place:

- Engine: `piper_windows_amd64.zip` from the
  [Piper releases](https://github.com/rhasspy/piper/releases), unzipped in
  `read_aloud_piper\bin` so that `read_aloud_piper\bin\piper\piper.exe` exists.
- Voices: the `.onnx` and its `.onnx.json` from
  [piper-voices](https://huggingface.co/rhasspy/piper-voices), in
  `read_aloud_piper\voices`.

## It takes a lot of disk space

Temporary WAV files are deleted when each reading ends, and those that survive a
crash are cleaned when the resident process starts. To empty them now:

```powershell
.\read_aloud.ps1 -Stop
Remove-Item .\read_aloud_piper\tmp\*.wav -Force
```

What takes the most space are the models, all in `read_aloud_piper`: the engine
and the voices (60 to 115 MB each), the basic translation (112 MB), the High one
(1.17 GB), the large model for the graphics card (4.6 GB) and the dictionary
(about 80 MB). Remove a translator or the dictionary in Settings, Models and
computer, **Downloads and repair**, and a language, with its voices, in Settings,
Languages and voices.

## Remove the automatic start

```powershell
.\install_startup.ps1 -Uninstall
```

It deletes the shortcuts in the Startup folder and closes the resident process.
The files in the repository are not touched.
