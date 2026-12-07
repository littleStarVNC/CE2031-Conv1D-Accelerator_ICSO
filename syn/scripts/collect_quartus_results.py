#!/usr/bin/env python3
"""Collect LE / register / memory / pin / Fmax / WNS / TNS / power numbers from the Quartus
report files into one markdown table (run by run_quartus.sh)."""
import re, sys, pathlib
d = pathlib.Path(sys.argv[1]); out = pathlib.Path(sys.argv[2])
def read(ext):
    f = list(d.glob(f"*.{ext}"))
    return f[0].read_text(errors="replace") if f else ""
fit, sta, pw = read("fit.summary"), read("sta.summary"), read("pow.summary")
def grab(txt, key):
    m = re.search(rf"{re.escape(key)}\s*:\s*(.+)", txt); return m.group(1).strip() if m else "n/a"
rows = [("Total logic elements", grab(fit, "Total logic elements")),
        ("Total registers", grab(fit, "Total registers")),
        ("Total pins", grab(fit, "Total pins")),
        ("Total memory bits", grab(fit, "Total memory bits")),
        ("Embedded Multiplier 9-bit elements", grab(fit, "Embedded Multiplier 9-bit elements"))]
# sta.summary lists Type / Slack / TNS blocks
blocks = re.findall(r"Type\s*:\s*(.+?)\s*\nSlack\s*:\s*(\S+)\s*\nTNS\s*:\s*(\S+)", sta)
for t, s, n in blocks: rows.append((f"{t}: slack (WNS) / TNS [ns]", f"{s} / {n}"))
fm = re.search(r"Fmax.*?\n.*?([\d.]+) MHz", (d/"../../syn/reports/fmax_summary.rpt").read_text(errors="replace") if (d/"../../syn/reports/fmax_summary.rpt").exists() else "")
rows.append(("Fmax (Slow model)", f"{fm.group(1)} MHz" if fm else "see syn/reports/fmax_summary.rpt"))
for k in ("Total Thermal Power Dissipation", "Core Dynamic Thermal Power Dissipation", "Core Static Thermal Power Dissipation", "I/O Thermal Power Dissipation"):
    rows.append((k, grab(pw, k)))
out.write_text("| Metric | Value |\n|---|---|\n" + "\n".join(f"| {a} | {b} |" for a, b in rows) + "\n")
print("wrote", out)
