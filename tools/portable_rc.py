"""Build a separate local evaluation copy from this RC and existing Piper assets."""
import argparse
import hashlib
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VERSION = "1.11.0-rc.5"
BASE = Path("read_aloud_piper")


def change(path, old, new):
    data = path.read_bytes()
    if data.count(old.encode()) != 1:
        raise ValueError(f"Unexpected source in {path}: {old}")
    nl = "\r\n" if b"\r\n" in data else "\n"
    path.write_bytes(data.replace(old.encode(), new.replace("\n", nl).encode()))


def profile(out):
    core = out / "lib/ReadAloud.Core.ps1"
    change(core, "'read_aloud_pipe'", "'read_aloud_pipe_rc_1110_5'")
    change(core, "return $defaults", """$defaults.ContinuousAudio = $true
    $defaults.UpdateAuto = $false
    $defaults.UpdateCheck = $false
    $defaults.EngineEs = 'piper'
    $defaults.EngineEn = 'piper'
    $defaults.BasicVoice = 'piper'
    $defaults.QwenWorkDir = ''
    $defaults.TranslateQuality = 'basic'
    foreach ($key in @($defaults.Keys)) {
        if ($key -like 'Hotkey*') { $defaults[$key] = '' }
    }
    return $defaults""")
    hotkeys = out / "lib/ReadAloud.Hotkeys.ps1"
    change(hotkeys, "param([IntPtr]$Handle, $Hotkeys)",
           "param([IntPtr]$Handle, $Hotkeys)\n    foreach ($key in @($Hotkeys.Keys)) { $Hotkeys[$key] = '' }")
    daemon = out / "read_aloud_daemon.ps1"
    change(daemon, "Global\\read_aloud_daemon_v2", "Global\\read_aloud_daemon_rc_1110_5")
    settings = out / "lib/ReadAloud.Settings.ps1"
    for file, title in [(daemon, "Read Aloud"), (settings, "Ajustes de Read Aloud")]:
        change(file, f'Title="{title}"', f'Title="{title} {VERSION}"')
        line = next(x.strip() for x in file.read_text(encoding="utf-8-sig").splitlines()
                    if "$script:tray.Text = $(if" in x)
        replacement = "$script:tray.Text = 'Read Aloud " + VERSION + "'"
        if line.startswith("if"):
            replacement = "if ($script:tray) { " + replacement + " }"
        change(file, line, replacement)
    for name in ["Step-UpdateCheck", "Register-SupportUse", "Invoke-VoiceRepair", "Search-Updates"]:
        header = f"function {name} {{"
        stop = "return $false" if name == "Invoke-VoiceRepair" else "return"
        change(settings if name == "Search-Updates" else daemon, header, header + "\n    " + stop)
    event = "$aj.BtnActualizar.Add_Click({ Search-Updates })"
    change(settings, event, event + """
foreach ($controlRC in 'PagDescargas','PagAtajos','BtnActualizar','ActualizarSolo','AvisoUpdate','TradCalidad','BtnDescargas','BtnTradDescargas','BtnDicDescargas') {
    $elementoRC = $ajustesVentana.FindName($controlRC)
    if ($null -ne $elementoRC) { $elementoRC.IsEnabled = $false }
}""")
    template = (out / "abrir_ajustes_read_aloud.vbs").read_bytes()
    for name, option in [("Leer portapapeles", ""), ("Traducir portapapeles", "-Translate"),
                         ("Pausa o continuar", "-Toggle"), ("Detener", "-Stop")]:
        (out / (name + ".vbs")).write_bytes(template[template.index(b"Set fso"):].replace(
            b"-ShowSettings", option.encode()))


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def build(live, out):
    if (ROOT / "VERSION").read_text().strip() != VERSION:
        raise ValueError("Wrong version")
    if out.exists() or any(p in out.parents for p in [live, ROOT]):
        raise ValueError("Choose a new directory outside both installations")
    files = {}

    def add(root, rel):
        path = root / rel
        if not path.is_file() or path.resolve() != path.absolute():
            raise ValueError(path)
        files[Path(rel)] = path

    for rel in ("VERSION LICENSE NOTICE CHANGELOG.md read_aloud.ps1 read_aloud_daemon.ps1 "
                "stop_read_aloud.ps1 iniciar_read_aloud.vbs cerrar_read_aloud.vbs "
                "abrir_ajustes_read_aloud.vbs").split():
        add(ROOT, rel)
    for pattern in ("lib/*.ps1", "lib/*.py", "lib/*.cs", "config/idiomas/*.json",
                    "config/terms_*.tsv", "config/settings.psd1", "config/idiomas.psd1",
                    "config/traduccion.psd1"):
        for path in ROOT.glob(pattern):
            add(ROOT, path.relative_to(ROOT))
    for rel in ("read_aloud.ico", "traduccion/translateLocally/translateLocally.exe",
                "bin/piper/piper.exe", "bin/piper/libtashkeel_model.ort",
                "bin/piper/onnxruntime.dll", "bin/piper/onnxruntime_providers_shared.dll",
                "bin/piper/espeak-ng.dll", "bin/piper/piper_phonemize.dll"):
        add(live, BASE / rel)
    for voice in ["es_MX-claude-high", "en_US-lessac-high"]:
        for suffix in [".onnx", ".onnx.json"]:
            add(live, BASE / "voices" / (voice + suffix))
    for pair in ["en-es", "es-en"]:
        lang = pair.replace("-", "")
        folder = BASE / "traduccion/translateLocally/models" / (pair + "-base-memory")
        for name in ("config.intgemm8bitalpha.yml", "model_info.json", f"vocab.{lang}.spm",
                     f"lex.50.50.{lang}.s2t.bin", f"model.{lang}.intgemm.alphas.bin"):
            add(live, folder / name)
    for path in (live / BASE / "bin/piper/espeak-ng-data").rglob("*"):
        if path.is_file():
            add(live, path.relative_to(live))
    out.mkdir()
    for rel, src in files.items():
        dest = out / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, dest)
    profile(out)
    for folder in ["runtime", "tmp/cache"]:
        (out / BASE / folder).mkdir(parents=True)
    shutil.copyfile(ROOT / "tools/LEEME-RC.md", out / "LEEME-RC.md")
    lines = []
    for path in sorted(out.rglob("*")):
        if path.is_file():
            rel = path.relative_to(out)
            value = digest(path)
            if BASE in rel.parents and digest(files[rel]) != value:
                raise ValueError(rel)
            lines.append(f"{value}  {rel.as_posix()}\n")
    (out / "SHA256SUMS.txt").write_text("".join(lines), encoding="utf-8")
    print(out, len(lines))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("live", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    build(args.live.resolve(), args.out.resolve())
