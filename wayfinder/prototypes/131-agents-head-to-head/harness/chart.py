#!/usr/bin/env python3
"""Draw results/agents-head-to-head.svg from results/summary.json: one small panel per measure,
one bar per arm, each arm in the same colour in every panel, every bar labelled with its value."""

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
# The run to draw: `chart.py` draws the first run in results/, `chart.py results-2` another.
RES = os.path.join(os.path.dirname(HERE), sys.argv[1] if len(sys.argv) > 1 else "results")

ARMS = [("elixir", "Elixir", "#257de0"), ("gleam", "Gleam", "#f47230"),
        ("bs-cold", "B# cold", "#00b894"), ("bs-primed", "B# primed", "#f2a600")]


def panels(s):
    def per_run(arm, key):
        return s[arm][key] / s[arm]["runs"]
    return [
        ("Attempts to a correct answer", "mean source versions per run (lower is better)",
         lambda a: s[a]["mean_attempts_to_correct"], "{:.1f}"),
        ("Compiled at the first attempt", "runs that compiled at their first version",
         lambda a: s[a]["compiled_first"], "{:d}"),
        ("Faults the compiler caught", "versions refused at compile time, all runs",
         lambda a: s[a]["versions_compile_error"] + s[a]["versions_type_warning"], "{:d}"),
        ("Faults found only by running", "versions that compiled and then crashed",
         lambda a: s[a]["versions_runtime_error"], "{:d}"),
        ("Cost per run", "US dollars of model use",
         lambda a: per_run(a, "cost_usd"), "${:.2f}"),
        ("Wall time per run", "median seconds",
         lambda a: s[a]["median_wall_s"], "{:.0f}s"),
    ]


def subtitle(s):
    runs = sum(s[a]["runs"] for a, _, _ in ARMS)
    solved = sum(s[a]["solved"] for a, _, _ in ARMS)
    per_arm = sorted({s[a]["runs"] for a, _, _ in ARMS})
    arms = "/".join(str(n) for n in per_arm)
    return (f"claude-sonnet-5-5, {arms} runs per arm; {solved} of {runs} runs reached both "
            "correct answers")


def esc(t):
    return t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def main():
    with open(os.path.join(RES, "summary.json")) as f:
        s = json.load(f)
    pw, ph, cols = 360, 170, 2
    ps = panels(s)
    rows = (len(ps) + cols - 1) // cols
    W, H = cols * pw + 40, rows * ph + 90
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" '
           'font-family="-apple-system, Segoe UI, Helvetica, Arial, sans-serif">',
           '<style>.t{fill:#191919}.s{fill:#666666}.g{stroke:#e3e3e3}'
           '@media (prefers-color-scheme: dark){.bg{fill:#191919}.t{fill:#efefef}.s{fill:#9c9c9c}'
           '.g{stroke:#383838}}</style>',
           f'<rect class="bg" width="{W}" height="{H}" fill="#ffffff"/>',
           '<text class="t" x="20" y="30" font-size="17" font-weight="600">Agents writing AoC 2026 '
           'Days 1–6: Elixir, Gleam, B# cold, B# primed</text>',
           f'<text class="s" x="20" y="50" font-size="12">{esc(subtitle(s))}</text>']
    for n, (title, sub, fn, fmt) in enumerate(ps):
        x0 = 20 + (n % cols) * pw
        y0 = 70 + (n // cols) * ph
        vals = [fn(a) for a, _, _ in ARMS]
        top = max([v for v in vals if v is not None] or [0]) or 1
        out.append(f'<text class="t" x="{x0}" y="{y0 + 14}" font-size="13" font-weight="600">'
                   f'{esc(title)}</text>')
        out.append(f'<text class="s" x="{x0}" y="{y0 + 30}" font-size="11">{esc(sub)}</text>')
        bx, bw = x0 + 72, pw - 72 - 70
        out.append(f'<line class="g" x1="{bx}" y1="{y0 + 40}" x2="{bx}" y2="{y0 + 40 + 4 * 26}" '
                   'stroke-width="1"/>')
        for i, ((arm, label, colour), v) in enumerate(zip(ARMS, vals)):
            y = y0 + 44 + i * 26
            out.append(f'<text class="t" x="{bx - 8}" y="{y + 14}" font-size="12" '
                       f'text-anchor="end">{esc(label)}</text>')
            if v is None:
                out.append(f'<text class="s" x="{bx + 6}" y="{y + 14}" font-size="12">no solved run</text>')
                continue
            w = bw * v / top
            if v == 0:
                w = 0
            else:
                w = max(w, 5)
                out.append(f'<path d="M{bx},{y + 2} h{w - 4} a4,4 0 0 1 4,4 v10 a4,4 0 0 1 -4,4 '
                           f'h-{w - 4} z" fill="{colour}"><title>{esc(label)}: '
                           f'{esc(fmt.format(v))}</title></path>')
            out.append(f'<text class="t" x="{bx + w + 6}" y="{y + 14}" font-size="12">'
                       f'{esc(fmt.format(v))}</text>')
    out.append("</svg>")
    with open(os.path.join(RES, "agents-head-to-head.svg"), "w") as f:
        f.write("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
