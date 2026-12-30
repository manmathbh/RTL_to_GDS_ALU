"""Copy the curated outputs of a finished LibreLane run into the repository.

    python3 scripts/collect_results.py [--run runs/signoff]

Fills reports/, results/final/, src/alu_16bit_synth.v and alu_16bit.gds, then
rewrites the results table in README.md from the run's own metrics. Refuses to
collect a run that is not clean. Only the standard library is needed.
"""
import argparse
import csv
import json
import os
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DESIGN = "alu_16bit"
CORNERS = [f"{rc}_{pvt}" for pvt in ("tt_025C_1v80", "ss_100C_1v60", "ff_n40C_1v95")
           for rc in ("min", "nom", "max")]
MUST_BE_ZERO = [
    "magic__drc_error__count", "klayout__drc_error__count", "route__drc_errors",
    "design__lvs_error__count", "design__xor_difference__count",
    "antenna__violating__nets", "antenna__violating__pins",
    "timing__setup__tns", "timing__hold__tns",
    "timing__setup_vio__count", "timing__hold_vio__count",
    "design__max_slew_violation__count", "design__max_cap_violation__count",
    "design__max_fanout_violation__count", "design__power_grid_violation__count",
    "design__critical_disconnected_pin__count",
]


def scrub(text):
    """Replace machine-specific absolute paths."""
    pdk = os.environ.get("PDK_ROOT", str(Path.home() / ".ciel"))
    return text.replace(str(ROOT) + "/", "").replace(str(ROOT), ".").replace(pdk, "$PDK_ROOT")


def step(run, name, index=0):
    """Directory of the index-th step called name, in execution order."""
    dirs = sorted((d for d in run.iterdir()
                   if re.fullmatch(rf"\d+-{name}(-\d+)?", d.name)),
                  key=lambda d: int(d.name.split("-")[0]))
    if not dirs:
        sys.exit(f"error: step {name} not found in {run}")
    return dirs[index]


def put(src, dst):
    dst = ROOT / dst
    dst.parent.mkdir(parents=True, exist_ok=True)
    if src.suffix == ".gds":
        shutil.copyfile(src, dst)
    else:
        dst.write_text(scrub(src.read_text()))


def write(dst, text):
    dst = ROOT / dst
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(scrub(text))


def total_power(rpt):
    return float(re.search(r"^Total\s+\S+\s+\S+\s+\S+\s+(\S+)", rpt.read_text(), re.M)[1])


def collect_reports(run):
    synth, sta = step(run, "yosys-synthesis"), step(run, "openroad-stapostpnr")
    put(synth / "reports/stat.rpt", "reports/synthesis/area_cells.rpt")
    put(synth / "reports/chk.rpt", "reports/synthesis/checks.rpt")
    put(step(run, "openroad-staprepnr") / "summary.rpt", "reports/synthesis/sta_pre_pnr.rpt")

    put(step(run, "openroad-floorplan") / "openroad-floorplan.log",
        "reports/floorplan/floorplan.rpt")
    put(step(run, "openroad-generatepdn") / "openroad-generatepdn.log",
        "reports/floorplan/pdn.rpt")

    for name in ("globalplacement", "detailedplacement"):
        put(step(run, f"openroad-{name}") / f"openroad-{name}.log",
            f"reports/placement/{name}.rpt")

    put(step(run, "openroad-cts") / "cts.rpt", "reports/cts/cts.rpt")
    mid = step(run, "openroad-stamidpnr", -2)
    put(mid / "max.rpt", "reports/cts/sta_setup.rpt")
    put(mid / "min.rpt", "reports/cts/sta_hold.rpt")

    put(step(run, "openroad-globalrouting") / "openroad-globalrouting.log",
        "reports/routing/global_routing.rpt")
    drt = (step(run, "openroad-detailedrouting") / f"{DESIGN}.drc").read_text()
    write("reports/routing/detailed_routing_drc.rpt", drt or "No routing DRC violations.\n")
    put(step(run, "odb-reportwirelength") / "wire_lengths.csv",
        "reports/routing/wire_lengths.csv")

    so = "reports/signoff"
    put(step(run, "magic-drc") / "reports/drc.magic.rpt", f"{so}/drc.rpt")
    put(step(run, "klayout-drc") / "reports/drc.klayout.json", f"{so}/drc_klayout.json")
    put(step(run, "netgen-lvs") / "reports/lvs.netgen.rpt", f"{so}/lvs.rpt")
    put(step(run, "openroad-checkantennas", -1) / "reports/antenna_summary.rpt",
        f"{so}/antenna.rpt")
    irdrop = (step(run, "openroad-irdropreport") / "irdrop.rpt").read_text()
    for net in ("VPWR", "VGND"):
        block = re.search(rf"#+ IR report #+\nNet\s+: {net}\n.*?\n#+\n", irdrop, re.S)
        write(f"{so}/irdrop-{net}.rpt", block[0])

    out = [(sta / "summary.rpt").read_text()]
    for corner in CORNERS:
        for kind, label in (("max", "setup"), ("min", "hold")):
            text = (sta / corner / f"{kind}.rpt").read_text()
            paths = re.split(r"(?=^Startpoint)", text, flags=re.M)
            out.append(f"\n==== {corner}: worst {label} path ====\n{paths[1].rstrip()}\n")
        put(sta / corner / "checks.rpt", f"{so}/checks/{corner}.rpt")
    write(f"{so}/sta.rpt", "".join(out))
    write(f"{so}/power.rpt", "\n".join(
        f"==== {c} ====\n{(sta / c / 'power.rpt').read_text().strip()}\n" for c in CORNERS))
    put(step(run, "misc-reportmanufacturability") / "manufacturability.rpt",
        "reports/manufacturability.rpt")
    put(run / "final/metrics.csv", "reports/metrics.csv")
    return sta


def collect_views(run):
    final = run / "final"
    base = "results/final"
    put(step(run, "yosys-synthesis") / f"{DESIGN}.nl.v", f"src/{DESIGN}_synth.v")
    put(final / f"gds/{DESIGN}.gds", f"{base}/gds/{DESIGN}.gds")
    put(final / f"gds/{DESIGN}.gds", f"{DESIGN}.gds")
    put(final / f"def/{DESIGN}.def", f"{base}/def/{DESIGN}.def")
    put(final / f"lef/{DESIGN}.lef", f"{base}/lef/{DESIGN}.lef")
    put(final / f"sdc/{DESIGN}.sdc", f"{base}/sdc/{DESIGN}.sdc")
    put(final / f"spice/{DESIGN}.spice", f"{base}/spice/{DESIGN}.spice")
    put(final / f"nl/{DESIGN}.nl.v", f"{base}/verilog/gl/{DESIGN}.v")
    put(final / f"pnl/{DESIGN}.pnl.v", f"{base}/verilog/gl/{DESIGN}.powered.v")
    for view in ("lib", "sdf", "spef"):
        for f in sorted((final / view).glob("*/*")):
            put(f, f"{base}/{view}/{f.name}")


def results_table(run, m, sta):
    cfg = json.loads((run / "resolved.json").read_text())
    f = lambda k: float(m[k])
    worst = lambda kind: min(CORNERS, key=lambda c: f(f"timing__{kind}__ws__corner:{c}"))
    period = float(cfg["CLOCK_PERIOD"])
    die = [float(x) for x in m["design__die__bbox"].split()]
    taps = int(m["design__instance__count__class:tap_cell"])
    cells = int(m["design__instance__count__stdcell"])
    power = {c: total_power(sta / c / "power.rpt") * 1e3 for c in CORNERS}
    hot = max(power, key=power.get)
    ir = {n: re.search(r"Worstcase IR drop:\s*(\S+) V\nPercentage drop\s*:\s*(\S+) %",
                       (ROOT / f"reports/signoff/irdrop-{n}.rpt").read_text())
          for n in ("VPWR", "VGND")}
    rows = [
        ("Technology", "SkyWater 130 nm, `sky130A` / `sky130_fd_sc_hd`"),
        ("Clock", f"{period:g} ns ({1e3 / period:.1f} MHz)"),
        ("Standard cells", f"{cells - taps} logic, clock and buffer cells "
                           f"({m['design__instance__count__class:sequential_cell']} flip-flops), "
                           f"plus {taps} tap cells"),
        ("Total nets", m["design__nets"]),
        ("Die area", f"{f('design__die__area'):,.0f} µm² ({die[2]:g} × {die[3]:g} µm)"),
        ("Core area", f"{f('design__core__area'):,.0f} µm², "
                      f"{100 * f('design__instance__utilization'):.1f}% utilised"),
        ("Total power (default activity)",
         f"{power['nom_tt_025C_1v80']:.2f} mW typical, {power[hot]:.2f} mW worst (`{hot}`)"),
        ("Worst setup slack", f"+{f('timing__setup__ws'):.3f} ns (`{worst('setup')}`)"),
        ("Worst hold slack", f"+{f('timing__hold__ws'):.3f} ns (`{worst('hold')}`)"),
        ("TNS, setup / hold", f"{f('timing__setup__tns'):g} / {f('timing__hold__tns'):g} ns, "
                              "all 9 corners"),
        ("Max slew / cap / fanout violations",
         " / ".join(m[f"design__max_{k}_violation__count"] for k in ("slew", "cap", "fanout"))),
        ("DRC errors, Magic / KLayout",
         f"{m['magic__drc_error__count']} / {m['klayout__drc_error__count']}"),
        ("LVS errors (Netgen)", m["design__lvs_error__count"]),
        ("Antenna violations", m["antenna__violating__nets"]),
        ("GDS XOR differences, Magic vs KLayout", m["design__xor_difference__count"]),
        ("Worst IR drop, typical corner",
         ", ".join(f"{n} {float(ir[n][1]) * 1e3:.2f} mV ({ir[n][2]}%)" for n in ir)),
        ("Routed wire length", f"{f('route__wirelength'):,.0f} µm, {f('route__vias'):,.0f} vias"),
    ]
    table = "| Metric | Result |\n|---|---|\n" + "".join(f"| {a} | {b} |\n" for a, b in rows)
    corners = "| Corner | Setup slack (ns) | Hold slack (ns) |\n|---|---|---|\n" + "".join(
        f"| `{c}` | +{f(f'timing__setup__ws__corner:{c}'):.3f} "
        f"| +{f(f'timing__hold__ws__corner:{c}'):.3f} |\n" for c in CORNERS)
    return table, corners


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--run", type=Path, default=ROOT / "runs/signoff")
    run = ap.parse_args().run.resolve()
    with open(run / "final/metrics.csv", newline="") as fh:
        m = dict(row for row in csv.reader(fh) if len(row) == 2)
    bad = [k for k in MUST_BE_ZERO if float(m[k]) != 0]
    if bad:
        sys.exit("error: run is not clean: " + ", ".join(f"{k}={m[k]}" for k in bad))

    for d in ("reports", "results/final"):  # both are fully generated
        shutil.rmtree(ROOT / d, ignore_errors=True)
    sta = collect_reports(run)
    collect_views(run)
    table, corners = results_table(run, m, sta)
    readme = ROOT / "README.md"
    if readme.exists():
        text = readme.read_text()
        for tag, body in (("results", table), ("corners", corners)):
            text, n = re.subn(rf"(<!-- {tag}:begin.*?-->\n).*?(<!-- {tag}:end -->)",
                              lambda k: k[1] + body + k[2], text, flags=re.S)
            if n != 1:
                sys.exit(f"error: README.md has no unique {tag} block")
        readme.write_text(text)
    print(table)


if __name__ == "__main__":
    main()
