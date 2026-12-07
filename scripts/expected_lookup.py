#!/usr/bin/env python3
"""expected_lookup.py - look up values of golden/expected_conv1.hex (20,000 INT8 values).

Index = slot*5000 + channel*625 + position   (slot 0..3, channel 0..7, position 0..624)

  python3 scripts/expected_lookup.py plan             # the 20-point DE2 test table
  python3 scripts/expected_lookup.py get 0 0 102      # one point: slot 0, channel 0, position 102
  python3 scripts/expected_lookup.py random 20 7      # 20 random points (seed 7)
  python3 scripts/expected_lookup.py csv > golden_all.csv
"""
import os, random, sys

HERE = os.path.dirname(os.path.abspath(__file__))
GOLD = os.path.join(HERE, "..", "golden", "expected_conv1.hex")
OUT_LEN, OUT_CH, SLOTS = 625, 8, 4

def load():
    vals = [int(x, 16) for x in open(GOLD).read().split()]
    assert len(vals) == SLOTS * OUT_CH * OUT_LEN, len(vals)
    return [v - 256 if v > 127 else v for v in vals]

def sw_bits(slot, ch, pos):
    """SW[14:0] written from SW14 down to SW0: position[9:0], channel[2:0], slot[1:0]."""
    return format(pos, "010b") + format(ch, "03b") + format(slot, "02b")

def row(g, slot, ch, pos):
    v = g[slot * 5000 + ch * OUT_LEN + pos] if pos < OUT_LEN else None
    val = "blank (position >= 625)" if v is None else f"{v} (0x{v & 0xFF:02X})"
    return (f"| {slot} | {ch} | {pos:3d} | `{sw_bits(slot, ch, pos)}` | {pos:03X} | {val} |")

def plan(g):
    print("| Slot | Ch | Pos | SW[14:0] (SW14 ... SW0) | HEX4:HEX2 | Expected |")
    print("|---:|---:|---:|---|---|---|")
    for s in range(SLOTS):
        seg = g[s * 5000:(s + 1) * 5000]
        m = max(seg); i = seg.index(m)
        pts = [(s, 2, 0), (s, 2, 312), (s, 2, 624), (s, i // OUT_LEN, i % OUT_LEN), (s, 0, 625)]
        for p in pts: print(row(g, *p))

def main():
    g = load()
    a = sys.argv[1:] or ["plan"]
    if a[0] == "plan": plan(g)
    elif a[0] == "get": print(row(g, int(a[1]), int(a[2]), int(a[3])))
    elif a[0] == "random":
        n, seed = int(a[1]), int(a[2]) if len(a) > 2 else 1
        r = random.Random(seed)
        pts = []
        while len(pts) < n:
            s, c, p = r.randrange(SLOTS), r.randrange(OUT_CH), r.randrange(OUT_LEN)
            if g[s * 5000 + c * OUT_LEN + p] != 0: pts.append((s, c, p))   # non-zero points are the useful ones
        for p in pts: print(row(g, *p))
    elif a[0] == "csv":
        print("slot,channel,position,value")
        for s in range(SLOTS):
            for c in range(OUT_CH):
                for p in range(OUT_LEN): print(f"{s},{c},{p},{g[s * 5000 + c * OUT_LEN + p]}")
    else: sys.exit(__doc__)

if __name__ == "__main__":
    main()
