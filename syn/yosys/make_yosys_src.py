#!/usr/bin/env python3
"""Yosys 0.33's native frontend cannot parse `import pkg::*`. Generate copies of the
two files that use the package with the package body pasted into the module
(synthesis-equivalent). The real RTL in ../rtl is untouched. Run from syn/."""
import re, pathlib
pkg = pathlib.Path("../rtl/pkg/conv1_pkg.sv").read_text()
body = re.search(r"package\s+conv1_pkg\s*;(.*)endpackage", pkg, re.S).group(1)
out = pathlib.Path("yosys_src"); out.mkdir(exist_ok=True)
for rel in ("core/conv1d_engine.sv", "bus/conv1_apb_slave.sv"):
    s = pathlib.Path("../rtl/" + rel).read_text()
    assert "import conv1_pkg::*;" in s
    s = s.replace("import conv1_pkg::*;", "// ---- package body inlined for Yosys ----" + body)
    (out / pathlib.Path(rel).name).write_text(s)
print("yosys_src generated")
