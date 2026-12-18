#!/usr/bin/env python3

import csv
import sys

from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]

RESULTS = ROOT / "results"

B0_FILE = RESULTS / "B0" / "summary.csv"
X1_FILE = RESULTS / "X1" / "summary.csv"

OUTPUT_DIR = RESULTS / "comparison"


def fail(message):
    raise RuntimeError(message)


def read_summary(path):

    if not path.is_file():
        fail(f"Missing summary: {path}")

    with path.open(newline="") as fp:
        rows = list(csv.DictReader(fp))

    if len(rows) != 1:
        fail(f"Unexpected summary format: {path}")

    return rows[0]


def to_float(value):

    if value is None or value == "NA":
        return None

    return float(value)


def format_value(value, suffix=""):

    if value is None:
        return "NA"

    return f"{value:.6f}{suffix}"


def main():

    b0 = read_summary(B0_FILE)
    x1 = read_summary(X1_FILE)

    # --------------------------------------------------------
    # Validate experimental consistency
    # --------------------------------------------------------

    if b0["clock_period_ns"] != x1["clock_period_ns"]:
        fail("B0 and X1 clock constraints differ")

    if b0["commit"] != "17fdb7ec8c6076863bd8e3bc00e0adc6367b05cf":
        fail("Unexpected B0 commit in synthesis result")

    if x1["commit"] != "11ae59362e49c0a750ed877b058d32cf9eb356c0":
        fail("Unexpected X1 commit in synthesis result")

    b0_area = to_float(b0["area"])
    x1_area = to_float(x1["area"])

    b0_period = to_float(b0["minimum_period_ns"])
    x1_period = to_float(x1["minimum_period_ns"])

    b0_fmax = to_float(b0["fmax_mhz"])
    x1_fmax = to_float(x1["fmax_mhz"])

    if b0_area is None or x1_area is None:
        fail("Area metric unavailable")

    if b0_area == 0:
        fail("Invalid B0 area")

    area_overhead = (
        (x1_area / b0_area) - 1.0
    ) * 100.0

    period_change = None
    fmax_ratio = None

    if b0_period is not None and x1_period is not None:

        period_change = (
            (x1_period / b0_period) - 1.0
        ) * 100.0

    if b0_fmax is not None and x1_fmax is not None:

        fmax_ratio = x1_fmax / b0_fmax

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    # --------------------------------------------------------
    # Comparison CSV
    # --------------------------------------------------------

    rows = [
        {
            "metric": "Area",
            "B0": b0_area,
            "X1": x1_area,
            "change": f"{area_overhead:.4f}%",
        },
        {
            "metric": "Clock period (ns)",
            "B0": b0["clock_period_ns"],
            "X1": x1["clock_period_ns"],
            "change": "same constraint",
        },
        {
            "metric": "Worst slack (ns)",
            "B0": b0["worst_slack_ns"],
            "X1": x1["worst_slack_ns"],
            "change": "see timing reports",
        },
        {
            "metric": "Minimum period (ns)",
            "B0": b0["minimum_period_ns"],
            "X1": x1["minimum_period_ns"],
            "change": (
                f"{period_change:.4f}%"
                if period_change is not None
                else "NA"
            ),
        },
        {
            "metric": "Fmax (MHz)",
            "B0": b0["fmax_mhz"],
            "X1": x1["fmax_mhz"],
            "change": (
                f"{fmax_ratio:.4f}x"
                if fmax_ratio is not None
                else "NA"
            ),
        },
    ]

    csv_file = OUTPUT_DIR / "summary.csv"

    with csv_file.open("w", newline="") as fp:

        writer = csv.DictWriter(
            fp,
            fieldnames=[
                "metric",
                "B0",
                "X1",
                "change",
            ],
        )

        writer.writeheader()
        writer.writerows(rows)

    # --------------------------------------------------------
    # Markdown report
    # --------------------------------------------------------

    md_file = OUTPUT_DIR / "summary.md"

    with md_file.open("w") as fp:

        fp.write("# B0 vs X1 Synthesis Comparison\n\n")

        fp.write("| Metric | B0 | X1 | Change |\n")
        fp.write("|---|---:|---:|---:|\n")

        for row in rows:

            fp.write(
                f"| {row['metric']} "
                f"| {row['B0']} "
                f"| {row['X1']} "
                f"| {row['change']} |\n"
            )

        fp.write("\n## Derived metrics\n\n")

        fp.write(
            f"- Area overhead: **{area_overhead:.4f}%**\n"
        )

        if period_change is not None:

            fp.write(
                f"- Minimum-period change: "
                f"**{period_change:.4f}%**\n"
            )

        if fmax_ratio is not None:

            fp.write(
                f"- Fmax ratio (X1/B0): "
                f"**{fmax_ratio:.4f}x**\n"
            )

    print(f"Generated: {csv_file}")
    print(f"Generated: {md_file}")
    print(f"Area overhead: {area_overhead:.4f}%")

    if fmax_ratio is not None:
        print(f"Fmax ratio: {fmax_ratio:.4f}x")


if __name__ == "__main__":

    try:
        main()

    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)


