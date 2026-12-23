# Yomika-Voice privacy and connections

[Español](privacidad.md) · [Yomika-Voice](../README.md)

**Once you install a voice, you can listen offline.** Yomika-Voice passes your text to the voice engine on your computer. You may still see network activity because update checks are on by default.

## What happens to your data

| Feature | What happens |
|---|---|
| Local reading and translation | Installed engines process the content on your computer. Hy-MT2 communicates with a local server at `127.0.0.1`, an address on your own computer. |
| Installation, repair and optional models | The installer requests the components you select from providers including GitHub, Hugging Face and Mozilla’s model storage on Google Cloud. Providers can see the connecting IP address and requested file. |
| Updates | Yomika-Voice asks GitHub for the repository’s latest release and identifies itself as `ReadAloud`. The request does not include your reading text, audio or usage log. Installing an update downloads additional files. |
| Diagnostics | Copying diagnostics puts a summary on the clipboard. Check for paths and log excerpts before pasting it into a public issue. |

## Controlling connections and logs

In **Settings > About**, turn off **Update automatically**. Then turn off **Tell me when there is a new version** to stop automatic checks. Leaving the second option on keeps the daily GitHub check. You can still check manually.

Local event logging is on by default. It records timings, engines, controls and sentence characteristics in `read_aloud_piper/runtime/eventos_AAAA-MM.jsonl`. The default retention period is 12 months. Sentence text is off by default. Enabling `EventLogText` can put your reading text in the log. Set `EventLog = $false` to stop recording new events. This leaves existing files in place.

A separate local file, `runtime/apoyo.json`, stores a usage count and up to ten distinct dates of use to decide when to suggest supporting the project on GitHub. Counting stops once the prompt has been shown. Opening the link connects your browser to GitHub.

## Scope

ONNX Runtime, used by the Qwen3-TTS voice, includes telemetry to Microsoft in some official builds, on by default. Yomika-Voice turns it off (`ORT_DISABLE_TELEMETRY`) before loading it. We checked the Linux build inside a container with no network. We did not find that code in the Windows build we reviewed.

We found no automatic transmission of these metrics to the developers in the reader code we reviewed. Third-party libraries and engines can change between versions. This review does not certify network isolation for every executable. Voice preparation and training have their own dependencies and need separate review.
