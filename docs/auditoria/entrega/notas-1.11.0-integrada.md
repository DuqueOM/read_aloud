# Borrador de las notas de la 1.11.0 integrada

Sin publicar. Describe la rc.14, que reúne las anteriores y lo que vino después. En el release va el texto en inglés.

## English

**Read Aloud 1.11.0** plays a whole reading as one continuous stream, starts
long texts right away and keeps working when the computer runs short of memory
or disk space.

### Highlights

- Long texts start in about a second. The rest is prepared while it plays, and you can jump to a part that is not ready yet.
- Continuous audio is on by default. There is no handover between sentence files, and if the audio device fails the reading continues from the same sentence.
- Computer profiles decide how much memory and GPU Read Aloud may use. Your own settings are kept and come back with Automatic.
- Reading ahead is configurable, from everything to about 30 seconds.
- Read Aloud checks the free disk space before writing audio. It stops before filling the disk and continues by itself when there is space.
- A voice process that stops answering is replaced, and the reading continues. Stopping always answers at once.
- Loading the custom voice leaves much more system memory free, and it does not start with less than 2.4 GB free. Adding a new voice follows the same limit.
- A reading that already played in your custom voice waits for it instead of switching to another one. You can continue with the basic voice from the same sentence with one button.
- Uninstalling keeps your settings, history and dictionaries unless you answer that you want them deleted. A silent uninstall keeps them too.
- The speed, volume and "..." menus work with the keyboard, with a visible focus.
- Ranges such as "5–8 km", "$20–$30" and "10–15%" keep both ends with every engine.
- Forward and back move as many times as you press them, also while audio is being generated.
- Controls have names for screen readers, and notices are announced when they change.

### Known limitations

- The custom voice needs an NVIDIA card with at least 7 GB. Loading it briefly takes about 1.3 GB of system memory. Timings were measured on a single computer.
- The voice identity check only works after calibrating your custom voice.
- If a voice process freezes completely, the reading takes about two minutes to continue on its own. Stopping or starting another reading does not wait.
- If continuous audio fails in the middle of a sentence, a short silence can be heard while it recovers.
- The installer is not code-signed, so Windows may show a warning.

### Going back to 1.10.3

1. Turn off automatic updates in Settings, About, or 1.11.0 will be installed again.
2. Quit Read Aloud from the tray icon and uninstall it, keeping your data when asked. The voices are downloaded again.
3. Install `ReadAloud-Setup-1.10.3.exe` from the 1.10.3 release.

1.10.3 opens settings files from 1.11.0 and ignores the options it does not know, including profiles and reading ahead.
