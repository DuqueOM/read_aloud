"""Ensayo local con Inno Setup. No arranca el lector, no registra la aplicación ni usa datos reales.

BLOQUEADO desde el 22 de diciembre de 2026: una revisión automática lo detuvo por
telemetría a dc.services.visualstudio.com. No ejecutarlo, ni una variante, hasta que
una persona lo autorice (docs/auditoria/H8/DESINSTALAR.md). Adaptado al código
actual sin ejecutarlo.
"""
from pathlib import Path
import subprocess
import sys
import time
from tempfile import TemporaryDirectory
from uuid import uuid4

SOURCE = Path(__file__).resolve().parents[3] / "instalador/read_aloud.iss"


def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=60, creationflags=subprocess.CREATE_NO_WINDOW)
    if result.returncode:
        raise RuntimeError((result.stderr + result.stdout).decode(errors="replace"))


def check(compiler, mode, upgrade):
    text = SOURCE.read_text(encoding="utf-8-sig")
    helpers = text[text.index("function MismoContenido") : text.index("// Al actualizar, el proceso residente tiene")]
    code = helpers + text[text.index("// Al desinstalar, los datos de la persona") :]
    if any(x in code.lower() for x in ("regdelete", "{userappdata}", "exec(", "shellexec(")):
        raise ValueError("La prueba solo permite operaciones en la instalación temporal")
    # Inno puede retirar el ejecutable antes de terminar la fase posterior.
    code += """\nprocedure DeinitializeUninstall;
begin
  SaveStringToFile(ExpandConstant('{app}\\fin-prueba.txt'), 'ok', False);
end;\n"""
    messages = "\n".join(line[3:] for line in text.splitlines() if line.startswith("en.") and
                         line.split("=")[0] in ("en.KeepData", "en.SettingsRecovery", "en.BackupFailed", "en.LockedLeft"))
    rule = next(line for line in text.splitlines() if line.startswith(r'Source: "..\config\settings.psd1"'))
    if "uninsneveruninstall" not in rule or "Conservar := True;" not in code or "<> IDNO" not in code:
        raise ValueError("La conservación debe ser la opción predeterminada")
    with TemporaryDirectory(prefix="ra-datos-") as tmp:
        root = Path(tmp).resolve()
        app = root/"app"
        (root/"settings.psd1").write_bytes(b"factory")
        ident = uuid4().hex
        for legacy in ([True, False] if upgrade else [False]):
            flags = "onlyifdoesntexist" if legacy else rule.split("Flags: ")[1]
            script = root/"ensayo.iss"
            script.write_text(rf"""[Setup]
AppId=RA-{ident}
AppName=RA-{ident}
AppVersion=1
DefaultDirName={{src}}\app
PrivilegesRequired=lowest
UsePreviousAppDir=no
CreateUninstallRegKey=no
DisableProgramGroupPage=yes
CloseApplications=no
RestartApplications=no
OutputDir=.
OutputBaseFilename=ensayo
[Files]
Source: "settings.psd1"; DestDir: "{{app}}\config"; Flags: {flags}
[CustomMessages]
{messages}
[Code]
{"" if legacy else code}
""", encoding="utf-8-sig")
            run(compiler, "/Q", script)
            run(root/"ensayo.exe", "/VERYSILENT", "/NORESTART", "/SUPPRESSMSGBOXES")
            if legacy:
                (app/"config/settings.psd1").write_bytes(b"settings")
        files = ["config/settings.psd1", "config/settings.local.psd1", "copia_de_config_anterior/terms_es.tsv",
                 "copia_de_config_anterior/settings-1.psd1", "read_aloud_piper/runtime/ajustes.json",
                 "read_aloud_piper/runtime/pronunciacion.json", "read_aloud_piper/runtime/historial.json"]
        expected = {}
        for i, name in enumerate(files):
            path = app/name
            path.parent.mkdir(exist_ok=True, parents=True)
            if i == 0 and upgrade:
                if path.read_bytes() != b"settings":
                    raise ValueError("La actualización cambió la configuración")
            else:
                path.write_bytes(bytes([i, 0, 255, 13, 10]))
            expected[path] = path.read_bytes()
        exe = app/"unins000.exe"
        if exe.resolve().parent != app or not exe.is_file():
            raise ValueError("No se encontró el desinstalador de prueba")
        run(exe, mode, "/SUPPRESSMSGBOXES", "/NORESTART")
        for _ in range(150):
            if not exe.exists() and (app/'fin-prueba.txt').exists():
                break
            time.sleep(0.1)
        changed = [path.name for path, data in expected.items() if not path.is_file() or path.read_bytes() != data]
        if exe.exists() or changed or not (app/'fin-prueba.txt').exists():
            print([str(p.relative_to(app)) for p in app.rglob("*")])
            raise ValueError((mode, upgrade, exe.exists(), changed))
        print(mode, "actualización" if upgrade else "nueva", "OK", len(expected))


if __name__ == "__main__":
    for switch in ("/VERYSILENT", "/SILENT"):
        for old in (False, True):
            check(Path(sys.argv[1]).resolve(strict=True), switch, old)
