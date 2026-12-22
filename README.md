# Read Aloud

English · [Español](README.es.md)

**Select text. Press a shortcut. Listen.** Read Aloud reads English and Spanish on your Windows PC, even when both appear in the same document.

**[Download for Windows](https://github.com/DuqueOM/read_aloud/releases/latest)** · [User guide](docs/guide.md) · [Watch the demo in Spanish](docs/media/demo.mp4)

Free · Windows 10 or 11, 64-bit · No account or dedicated GPU required for basic reading

![A selection plays with sentence and word highlighting, followed by a translation with the original below](docs/media/demo.gif)

https://github.com/user-attachments/assets/59986ab1-2789-42c1-a016-11651bd9fa13

## What you can do

- **Listen while you work.** Select a paragraph in your browser, press Ctrl+Alt+V and switch back to your notes.
- **Follow two languages.** Try “The next meeting starts at ten. La próxima reunión empieza a las diez.” The voice switches with the language.
- **Hear a translation.** Select a Spanish email and press Ctrl+Alt+T. Listen in English with the original below, or switch to subtitles to hear the Spanish.
- **Open long texts.** They start playing while the rest is prepared, and you can jump to a part that is not ready yet.
- **Choose how much of the computer it uses.** Profiles limit memory and graphics card use without changing your settings.
- **Learn a phrase.** Ctrl+click a word in the panel to look it up. Save words to a CSV file for Anki.

## Get started

1. Open the [latest release](https://github.com/DuqueOM/read_aloud/releases/latest) and choose `ReadAloud-Setup-<version>.exe` under **Assets**.
2. Run the installer. It downloads voices and offers optional translation and dictionary components. Look for the tray icon near the clock.
3. Select text in an app that lets you copy it and press **Ctrl+Alt+V**. No need to copy first.

## Keyboard shortcuts

| Action | Default shortcut |
|---|---|
| Read selection | Ctrl+Alt+V |
| Translate and read | Ctrl+Alt+T |
| Pause or resume | Ctrl+Alt+P |
| Stop | Ctrl+Alt+X |
| Back or forward 10 seconds | Ctrl+Alt+, or Ctrl+Alt+. |
| Faster or slower | Ctrl+Alt+R or Ctrl+Alt+L |

Change these in **Settings → Keyboard shortcuts**.

## Privacy

Reading and translation run on your computer. The selected text is not sent to a translation or speech service. Internet access is used for downloads and update checks on GitHub. Automatic updates are on by default and can be turned off. [What connects and when](docs/privacy.md). Review diagnostics before sharing them.

## Follow the text

![Translation panel with the translated sentence above the original](docs/media/traduccion.png)

Click a sentence to jump to it. Word highlighting follows estimated timing and can be a word ahead or behind.

## Common questions

**Why does Windows warn me?** The installer is unsigned. Check the source and compare the file with the matching SHA-256 checksum in the release. [Installation details](docs/guide.md#1-install-read-aloud).

**Do I need a graphics card?** Piper runs on the CPU. Kokoro is another CPU option on supported machines. High-quality and custom Qwen voices require an NVIDIA GPU with at least 8 GB of VRAM in 1.10.2.

**Which languages are available?** English and Spanish. French, German, Portuguese and Italian are optional demos that have not been reviewed by speakers of those languages.

**How do I uninstall it?** Open Windows Settings → Apps, find Read Aloud and choose Uninstall. You can keep your settings and dictionary.

## Help and credits

[User guide](docs/guide.md) · [Technical reference and development](docs/reference.md) · [Report a problem](https://github.com/DuqueOM/read_aloud/issues)

[Credits and component licenses](docs/reference.md#credits-and-license) · [Apache 2.0](LICENSE) · [Notices](NOTICE)
