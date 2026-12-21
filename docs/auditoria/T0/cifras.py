"""Auditar solo el texto previo a la sintesis, sin modelos ni red."""
import json
import sys

from pathlib import Path

if sys.argv[1] == "--solo-texto":
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from numeros_local import load_text_module

    qb = load_text_module(sys.argv[2])
else:
    sys.path.insert(0, sys.argv[1])
    import qwen_bloques as qb

for row in json.load(sys.stdin):
    parts = row.pop("partes")
    row["plan"] = " | ".join(p["texto"] for p in parts)
    row["final"] = row["plan"]
    if row["motor"] == "qwen":
        row["final"] = " | ".join(qb.para_decir(p["texto"], p["idioma"]) for p in parts)
    print(json.dumps(row, ensure_ascii=True))
