# Yomika-Voice for Windows

English · [Español](guia.md) · [Project home](../README.md)

Select a paragraph in a browser, document or email. Press **Ctrl+Alt+V** to listen or **Ctrl+Alt+T** to hear a translation. You can keep working in the original app while you listen.

## 1. Install Yomika-Voice

1. Open the [latest release](https://github.com/DuqueOM/yomika-voice/releases/latest). Under **Assets**, choose `Yomika-Voice-Setup-<version>.exe`. The ZIP files contain source code.
2. The installer is unsigned. Windows may display a SmartScreen warning. Check the source and compare the SHA-256 hash of your file with the matching `.sha256` file on the release page. This checks file integrity but cannot verify the publisher. If the source is unclear or the hashes differ, stop.
3. Run the installer. It downloads the voices. Select translation and the dictionary if you want them. Look for the Yomika-Voice icon near the clock, including the hidden icons menu.

Basic reading works on 64-bit Windows 10 and 11 without administrator rights or a dedicated graphics card. Internet access is needed for component downloads and update checks. Reading and translation use local models. You don't need an account.

## 2. Try your first selection

Select both sentences below and press **Ctrl+Alt+V**.

> The next meeting starts at ten. La próxima reunión empieza a las diez.

You don't need to copy first. Yomika-Voice detects the language of each sentence and can switch voices. The initial wait depends on your computer, your voice, the selection and whether the engine is already running. A scanned PDF may require text recognition before you can select words.

| Default shortcut | Action |
|---|---|
| Ctrl+Alt+V | Read the selection |
| Ctrl+Alt+P | Pause or resume |
| Ctrl+Alt+X | Stop |
| Ctrl+Alt+, and Ctrl+Alt+. | Go back or forward 10 seconds |
| Ctrl+Alt+R and Ctrl+Alt+L | Speed up or slow down |
| Ctrl+Alt+T | Translate and read the selection |

To change a shortcut, open **Settings → Keyboard shortcuts**, click the shortcut and press the new combination. Some keyboards use Ctrl+Alt as AltGr. Yomika-Voice warns you about combinations that interfere with typing.

## 3. Use the floating player

![The floating player while it reads](media/en/player.png)

Drag the top tab to move the player. Double-click it to return to the corner. Drag an edge to resize the player. On a narrow player, open **…** to find hidden controls. The speed, volume and **…** menus also work with the keyboard: Space opens them, the arrow keys move and Esc closes.

- Skip back or forward with the arrow buttons. Change the interval in the reading settings. Drag the progress bar to jump to a specific point.
- Click the speed or speaker control, or scroll over it to adjust speed or volume.
- Open the text panel to follow along. Use the gear for settings and the pin to keep the player open when reading ends. Reading and translation have separate pin settings.
- **Play** starts again after the end. **X** stops the reading and closes the bar. Yomika-Voice stays in the system tray.

## 4. Follow the text

![The text panel: the current sentence is highlighted and what was already read is dimmed](media/en/panel.png)

The panel highlights the current sentence and estimates the current word from the duration of the audio. The highlight can be a word ahead or behind. Turn word highlighting off under **Appearance** if you prefer.

Click a sentence to jump to it. Drag to select text and right-click to copy. Drag the panel edges or corners to resize it.

## 5. Translate or practice listening

![The panel with the translation above and the original sentence below](media/en/traduccion.png)

Select Spanish or English text and press **Ctrl+Alt+T**. You can also use the translation button while reading. If the translator is missing, open **Downloads and repair**.

- **Translation** reads the translation aloud and shows the original underneath. Use the copy button to copy the translation.
- **Subtitles mode** reads the original aloud and shows the translation underneath. Switch modes with the subtitles button to continue at the current sentence.
- **Uncertain translations.** If a figure changes, a negation is lost or something is missing, Yomika-Voice reads the original and tells you. For smaller doubts, choose what to do under **If the translation is uncertain**.
- **Names and corrections.** Write a name that should not be translated, or your own wording, such as `pull request = solicitud de cambios`. [How it works](translation.md#names-and-corrections).

Under **Translation quality**, Basic uses a lightweight local translator. High needs more memory. Automatic chooses among installed options that fit. When additional languages are installed, choose your primary and secondary languages in **Languages and voices**. French, German, Portuguese and Italian are demos that have not been reviewed by speakers of those languages.

## 6. Look up a word

Ctrl+click a word in the text panel or right-click and choose **Look up**. You can also select two to six words, such as “look forward to”. Listen to the pronunciation, read the definition and check other meanings. If the dictionary cannot match a meaning to the translated sentence, it labels the first dictionary meaning.

**Save** adds an entry to a local CSV file you can import into Anki. Change its location in the dictionary settings. If the dictionary is missing, follow the download prompt.

## 7. Find a setting or repair a component

Open the gear or double-click the tray icon. Search for a setting such as “pause” or “pronunciation”. Changes are saved automatically. Under **Pronunciation**, choose the language and voice, edit the pronunciation of a word, listen and save it. This changes how the word sounds when read.

Under **Models and computer**, two settings control how much Yomika-Voice uses:

- **Computer profile.** Limited computer reads with the lightest voice and translator. Balanced uses the best option that fits without closing your voice. Maximum asks first. Automatic follows your own settings.
- **Reading ahead.** How much audio is prepared in advance, from the whole text to about 30 seconds. Less saves battery and disk space. More lets you jump without waiting.

Use **Downloads and repair** to check what is installed, see download sizes and repair missing components. If speech is slow, try Piper before installing larger models.

<p align="center">
  <img src="media/en/ajustes.png" width="31%" alt="Settings: appearance">
  <img src="media/en/ajustes_idiomas.png" width="31%" alt="Settings: languages and voices">
  <img src="media/en/ajustes_traduccion.png" width="31%" alt="Settings: translation">
</p>

<p align="center">
  <img src="media/en/ajustes_pronunciacion.png" width="31%" alt="Settings: pronunciation">
  <img src="media/en/ajustes_atajos.png" width="31%" alt="Settings: keyboard shortcuts">
  <img src="media/en/ajustes_descargas.png" width="31%" alt="Settings: downloads and repair">
</p>

## 8. Use the tray menu

Right-click the icon near the clock to open settings, restart Yomika-Voice or exit completely. Exiting also turns off the global shortcuts. If your custom voice yielded the graphics card to translation, the menu can offer to switch back to it.

## 9. Update, troubleshoot or uninstall

**Settings → About → Update automatically** is on by default. Yomika-Voice checks GitHub at startup and daily. It verifies the download against its SHA-256 checksum, waits until you finish reading, then updates and restarts. To stop automatic checks, turn off **Update automatically** and then **Tell me when there is a new version**. **Check for updates** is always there. [Privacy and connections](privacy.md).

If a shortcut stops working, try a short selection in a different application and restart Yomika-Voice from the tray. If you still need help, use **Copy diagnostics** and review the contents before sharing anything in a [public issue](https://github.com/DuqueOM/yomika-voice/issues).

To remove the app, open Windows Settings, find Yomika-Voice under **Apps** and choose **Uninstall**. Your settings, history and dictionary are kept unless you answer that you want them deleted.

## 10. Choose or create a voice

If your custom voice stops, or memory runs short, a reading that was using it waits for it. Choose **Use the basic voice** to continue from the same sentence.

Custom and high-quality voices skip written laughter such as "haha" or "jajaja" and read the rest of the sentence. The text panel still shows it, and the installed voices still read it.

Start with the installed voices under **Languages and voices**. Piper is the lightweight option. Kokoro can run on the CPU for Spanish and English on supported computers.

The optional high-quality Qwen voices and custom Qwen workflow require an NVIDIA GPU with at least 8 GB of VRAM. You can import a compatible voice, create a voice from a 10–30 second recording, or train a voice from a larger collection using the command line. A short sample mainly captures timbre. Only use your own recordings or a voice you have permission to use.

More detail: [languages and voices](languages.md), [translation](translation.md), [settings](settings.md) and [troubleshooting](troubleshooting.md). [Training a voice](voz-personalizada.md) is only in Spanish.
