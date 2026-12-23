"""Ejecuta un programa en un AppContainer sin capacidades (sin salida de red).

Uso: python -I -S -B aislado.py carpeta programa [argumentos...]
La carpeta es una copia de laboratorio propia: recibe permiso para el
contenedor. El perfil es temporal y se elimina al terminar. Antes de lanzar el
programa comprueba que el contenedor no puede abrir sockets, ni sus hijos.
No cambia el cortafuegos ni la red del equipo.
"""
import base64
import ctypes as c
from ctypes import wintypes as w
import os
import subprocess
import sys
import uuid

P, D, Z = c.c_void_p, w.DWORD, c.c_size_t
kernel = c.WinDLL("kernel32", use_last_error=True)
adv = c.WinDLL("advapi32", use_last_error=True)
user = c.WinDLL("userenv")


class Startup(c.Structure):
    _fields_ = [("size", D), ("r1", P), ("desktop", P), ("title", P), ("dims", D * 7),
                ("flags", D), ("show", w.WORD), ("r2", w.WORD), ("r3", P),
                ("stdin", P), ("stdout", P), ("stderr", P), ("attrs", P)]


class Process(c.Structure):
    _fields_ = [("process", P), ("thread", P), ("pid", D), ("tid", D)]


class Capabilities(c.Structure):
    _fields_ = [("sid", P), ("caps", P), ("count", D), ("reserved", D)]


def api(lib, name, result, *types):
    fn = getattr(lib, name)
    fn.restype, fn.argtypes = result, types
    return fn


close = api(kernel, "CloseHandle", w.BOOL, P)
init = api(kernel, "InitializeProcThreadAttributeList", w.BOOL, P, D, D, P)
attach = api(kernel, "UpdateProcThreadAttribute", w.BOOL, P, D, Z, P, Z, P, P)
create = api(kernel, "CreateProcessW", w.BOOL, w.LPCWSTR, w.LPWSTR, P, P, w.BOOL, D, P,
             w.LPCWSTR, P, P)
wait = api(kernel, "WaitForSingleObject", D, P, D)
exit_code = api(kernel, "GetExitCodeProcess", w.BOOL, P, P)
kill = api(kernel, "TerminateProcess", w.BOOL, P, D)

POWERSHELL = os.path.join(os.environ["SystemRoot"], r"System32\WindowsPowerShell\v1.0\powershell.exe")
SOCKET = """
$s=New-Object Net.Sockets.Socket([Net.Sockets.AddressFamily]::InterNetwork,
  [Net.Sockets.SocketType]::Stream,[Net.Sockets.ProtocolType]::Tcp)
try { $s.Connect([Net.IPAddress]::Parse('GATEWAY'),53); exit 1 }
catch { $e=$_.Exception.GetBaseException()
  if ($e -is [Net.Sockets.SocketException]) { exit $e.NativeErrorCode }; exit 43 }
"""


def check(ok):
    if not ok:
        raise c.WinError(c.get_last_error())


def encoded(text):
    return base64.b64encode(text.encode("utf-16le")).decode()


def gateway():
    """El router local: fuera responde, asi que un fallo dentro es del contenedor."""
    text = ("[Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | "
            "Where-Object OperationalStatus -eq Up | ForEach-Object { $_.GetIPProperties().GatewayAddresses } | "
            "Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' } | "
            "Select-Object -First 1 -ExpandProperty Address | ForEach-Object ToString")
    return subprocess.run([POWERSHELL, "-NoProfile", "-NonInteractive", "-Command", text],
                          capture_output=True, text=True, check=True).stdout.strip()


def socket_command(nested, target):
    text = SOCKET.replace("GATEWAY", target)
    if nested:
        text = ("try { $i=New-Object Diagnostics.ProcessStartInfo; $i.UseShellExecute=$false; "
                f"$i.FileName='{POWERSHELL}'; "
                f"$i.Arguments='-NoProfile -NonInteractive -EncodedCommand {encoded(text)}'; "
                "$p=[Diagnostics.Process]::Start($i); $p.WaitForExit(); exit $p.ExitCode } "
                "catch { exit 50 }")
    return [POWERSHELL, "-NoProfile", "-NonInteractive", "-EncodedCommand", encoded(text)]


def launch(sid, args, folder, timeout):
    size = Z()
    init(None, 1, 0, c.byref(size))
    attrs = c.create_string_buffer(size.value)
    check(init(attrs, 1, 0, c.byref(size)))
    caps = Capabilities(sid=sid)
    check(attach(attrs, 0, 0x20009, c.byref(caps), c.sizeof(caps), None, None))
    start = Startup(size=c.sizeof(Startup), attrs=c.addressof(attrs))
    proc = Process()
    check(create(args[0], c.create_unicode_buffer(subprocess.list2cmdline(args)), None, None,
                 False, 0x08080000, None, folder, c.byref(start), c.byref(proc)))
    try:
        token, inside = P(), D()
        check(api(adv, "OpenProcessToken", w.BOOL, P, D, P)(proc.process, 8, c.byref(token)))
        check(api(adv, "GetTokenInformation", w.BOOL, P, D, P, D, P)(
            token, 29, c.byref(inside), 4, c.byref(D())))
        close(token)
        if not inside.value:
            kill(proc.process, 1)
            raise RuntimeError("el proceso no quedo en el contenedor")
        if wait(proc.process, timeout) != 0:
            kill(proc.process, 1)
            raise TimeoutError("sin respuesta")
        code = D()
        check(exit_code(proc.process, c.byref(code)))
        return code.value
    finally:
        close(proc.thread)
        close(proc.process)


def main():
    folder, args = os.path.abspath(sys.argv[1]), sys.argv[2:]
    name = "ReadAloudLab" + uuid.uuid4().hex[:12]
    sid = P()
    target = gateway()
    outside = subprocess.run(socket_command(False, target), stderr=subprocess.DEVNULL).returncode
    make = api(user, "CreateAppContainerProfile", c.c_long, w.LPCWSTR, w.LPCWSTR, w.LPCWSTR, P, D, P)
    hr = make(name, name, name, None, 0, c.byref(sid))
    if hr:
        raise OSError(f"perfil: 0x{hr & 0xFFFFFFFF:08X}")
    text = w.LPWSTR()
    check(api(adv, "ConvertSidToStringSidW", w.BOOL, P, P)(sid, c.byref(text)))
    grant = text.value
    try:
        subprocess.run(["icacls", folder, "/grant", f"*{grant}:(OI)(CI)M"], check=True,
                       stdout=subprocess.DEVNULL)
        inside = [launch(sid, socket_command(n, target), folder, 30000) for n in (False, True)]
        print(f"socket fuera={outside} dentro={inside[0]} hijo={inside[1]}", flush=True)
        # 1 es conexion abierta; 10013, bloqueo del contenedor.
        if outside != 1 or inside != [10013, 10013]:
            print("Aislamiento no acreditado", file=sys.stderr)
            return 2
        return launch(sid, args, folder, 600000) if args else 0
    finally:
        subprocess.run(["icacls", folder, "/remove", f"*{grant}"], stdout=subprocess.DEVNULL)
        api(user, "DeleteAppContainerProfile", c.c_long, w.LPCWSTR)(name)


if __name__ == "__main__":
    sys.exit(main())
