"""Render a window of simulation/alu_wave.vcd to simulation/alu_wave.png."""
import argparse
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from vcdvcd import VCDVCD

ROOT = Path(__file__).resolve().parent.parent
OPS = ("ADD SUB AND OR XOR NOT NAND NOR SLL SRL SRA SLT SLTU INC DEC PASS_A").split()
INK, MUTED, GRID = "#191919", "#666666", "#e6e6e6"
INPUT, OUTPUT = "#257de0", "#f47230"
SIGNALS = [  # name, is bus, colour
    ("clk", False, MUTED), ("rst_n", False, INPUT), ("valid_in", False, INPUT),
    ("opcode", True, INPUT), ("op_a", True, INPUT), ("op_b", True, INPUT),
    ("valid_out", False, OUTPUT), ("result", True, OUTPUT), ("zero", False, OUTPUT),
    ("carry", False, OUTPUT), ("overflow", False, OUTPUT), ("negative", False, OUTPUT),
]


def segments(tv, t0, t1):
    """Yield (start, end, value) clipped to [t0, t1]; tv is [(time, value)]."""
    for i, (t, v) in enumerate(tv):
        end = tv[i + 1][0] if i + 1 < len(tv) else t1
        if end > t0 and t < t1:
            yield max(t, t0), min(end, t1), v


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--vcd", default=ROOT / "simulation/alu_wave.vcd")
    ap.add_argument("--out", default=ROOT / "simulation/alu_wave.png")
    ap.add_argument("--start", type=float, default=20, help="ns")
    ap.add_argument("--end", type=float, default=230, help="ns")
    a = ap.parse_args()

    vcd = VCDVCD(str(a.vcd))
    ns = float(vcd.timescale["timescale"]) * 1e9
    t0, t1 = a.start, a.end
    fig, ax = plt.subplots(figsize=(17, 7), dpi=150)
    high, slope = 0.62, 0.5

    for row, (name, is_bus, colour) in enumerate(SIGNALS):
        y = -row
        key = next(s for s in vcd.signals
                   if s.split(".")[-1].split("[")[0] == name and s.count(".") == 1)
        segs = list(segments([(t * ns, v) for t, v in vcd[key].tv], t0, t1))
        if not is_bus:
            xs, ys = [], []
            for s, e, v in segs:
                level = y + (high if v == "1" else 0)
                xs += [s, e]
                ys += [level, level]
            ax.plot(xs, ys, color=colour, lw=1.6, solid_joinstyle="miter")
        else:
            for s, e, v in segs:
                mid = y + high / 2
                ax.fill([s, s + slope, e - slope, e, e - slope, s + slope],
                        [mid, y + high, y + high, mid, y, y],
                        facecolor=colour + "1f", edgecolor=colour, lw=1.2)
                if e - s >= 7:
                    if "x" in v.lower():
                        text = "x"
                    else:
                        text = OPS[int(v, 2)] if name == "opcode" else f"{int(v, 2):04X}"
                    ax.text((s + e) / 2, mid, text, ha="center", va="center",
                            fontsize=7.5, family="monospace", color=INK)
        ax.text(t0 - 2, y + high / 2, name, ha="right", va="center",
                fontsize=10, family="monospace", color=INK)

    first_edge = 5 + 10 * int((t0 + 4.999) // 10)
    for t in range(first_edge, int(t1) + 1, 10):
        ax.axvline(t, color=GRID, lw=0.8, zorder=0)
    ax.set_xlim(t0, t1)
    ax.set_ylim(-len(SIGNALS) + 0.7, 1)
    ax.set_yticks([])
    ax.set_xlabel("time (ns)", color=MUTED)
    ax.tick_params(colors=MUTED)
    for side in ("top", "left", "right"):
        ax.spines[side].set_visible(False)
    ax.spines["bottom"].set_color(GRID)
    ax.set_title("alu_16bit RTL simulation: directed vectors, result two clocks after "
                 "valid_in   (blue: inputs, orange: outputs)",
                 loc="left", fontsize=11, color=INK)
    fig.tight_layout()
    fig.savefig(a.out)
    print(f"wrote {a.out}")


if __name__ == "__main__":
    main()
