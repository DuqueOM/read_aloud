"""Compila un instalador de prueba que convive con Read Aloud: otra carpeta,
otro identificador, otros accesos, otra tuberia, y sin atajos ni actualizaciones.

    python instalador_prueba.py <etiqueta o rama> <version> <carpeta de salida>

La copia se instala en <carpeta de salida>/app. Con /VERYSILENT, /AUTOACTUALIZAR=1
y setup.ps1 -Repair se prueban la instalacion, la actualizacion, la vuelta atras
y la reparacion. Al desinstalar no se borra la clave de translateLocally.
"""

import io
import os
import subprocess
import sys
import tarfile
from pathlib import Path

R = str(Path(__file__).resolve().parents[3])
ref, ver, base = sys.argv[1:4]
base = Path(base).resolve()
out = base / ("src-" + ver)
out.mkdir(parents=True)
tar = subprocess.run(["git", "-C", R, "archive", ref], capture_output=True, check=True).stdout
tarfile.open(fileobj=io.BytesIO(tar)).extractall(out, filter="data")


def ch(f, *prs):
    p = out / f
    b = p.read_bytes()
    nl = b"\r\n" if b"\r\n" in b else b"\n"
    for a, c, n in prs:
        a = a.encode().replace(b"\n", nl)
        c = c.encode().replace(b"\n", nl)
        assert b.count(a) == n if n else b.count(a) > 0, (f, a, b.count(a))
        b = b.replace(a, c)
    p.write_bytes(b)


ch(
    "lib/ReadAloud.Core.ps1",
    ("'read_aloud_pipe'", "'read_aloud_pipe_instalador'", 1),
    ("return $defaults", "$defaults.UpdateAuto = $false; $defaults.UpdateCheck = $false\n    return $defaults", 1),
)
ch(
    "lib/ReadAloud.Hotkeys.ps1",
    (
        "param([IntPtr]$Handle, $Hotkeys)",
        "param([IntPtr]$Handle, $Hotkeys)\n    foreach ($key in @($Hotkeys.Keys)) { $Hotkeys[$key] = '' }",
        1,
    ),
)
ch("read_aloud_daemon.ps1", (r"Global\read_aloud_daemon_v2", r"Global\read_aloud_daemon_instalador", 1))
ch(
    "instalador/read_aloud.iss",
    ("2F89964E-7048-4278-8544-F7E83EDEB78F", "7C0E51AA-0000-4111-8222-LECTORPRUEBA", 1),
    # Sin UsePreviousAppDir=no, Inno reutiliza la carpeta de una prueba anterior.
    ("AppName=Read Aloud\n", "AppName=RA prueba\nUsePreviousAppDir=no\n", 1),
    ("AppVerName=Read Aloud ", "AppVerName=RA prueba ", 1),
    ("UninstallDisplayName=Read Aloud", "UninstallDisplayName=RA prueba", 1),
    (r"{localappdata}\Programs\Read Aloud", str(base / "app"), 1),
    (r"{autoprograms}\Read Aloud", r"{autoprograms}\RA prueba\Read Aloud", 1),
    (r"{autoprograms}\{cm:", r"{autoprograms}\RA prueba\{cm:", 0),
    (r"{autodesktop}\Read Aloud", r"{autodesktop}\RA prueba", 1),
    (r"{userstartup}\Read Aloud", r"{userstartup}\RA prueba", 1),
)
# Las revisiones anteriores a la corrección sí borraban estos datos compartidos.
iss = out / "instalador/read_aloud.iss"
if "RegDeleteKeyIncludingSubkeys" in iss.read_text(encoding="utf8"):
    ch(
        "instalador/read_aloud.iss",
        (r"RegDeleteKeyIncludingSubkeys(HKEY_CURRENT_USER, 'Software\translateLocally');", "", 1),
        (r"RemoveDir(ExpandConstant('{userappdata}\translateLocally'));", "", 1),
    )
iscc = next(
    p
    for p in [
        Path(os.environ["LOCALAPPDATA"]) / "Programs/Inno Setup 6/ISCC.exe",
        Path(os.environ["ProgramFiles(x86)"]) / "Inno Setup 6/ISCC.exe",
    ]
    if p.is_file()
)
r = subprocess.run(
    [str(iscc), "/Qp", "/DVersion=" + ver, str(out / "instalador/read_aloud.iss")],
    capture_output=True,
    text=True,
    errors="replace",
)
print(r.returncode, r.stdout[-600:], r.stderr[-600:])
print(*out.glob("dist/*"))
