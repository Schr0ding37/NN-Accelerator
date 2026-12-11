#!/usr/bin/env python3

import argparse
import re
import sys

from pathlib import Path
from collections import defaultdict


EXPECTED_OUTPUT_ELEMENTS = 1000

DEBUG_MAGIC = 0x44424731
DEBUG_STATUS_PASS = 2
DEBUG_STAGE_COMPLETE = 8

CUSTOM_INSTRUCTIONS = [
    ("xqmac8", 0x0000000B, 0x0600707F),
    ("xrequant", 0x0200000B, 0x0600707F),
]

HISTOGRAM_RE = re.compile(
    r"^\s*(?:0x)?([0-9a-fA-F]+)\s+(\d+)\s*$"
)

HISTOGRAM_SIZE_RE = re.compile(
    r"PC Histogram size:\s*(\d+)"
)

DISASM_RE = re.compile(
    r"^\s*([0-9a-fA-F]+):\s+"
    r"((?:(?:[0-9a-fA-F]{4}|[0-9a-fA-F]{8})\s+)+)"
    r"([.a-zA-Z][a-zA-Z0-9._]*)\b"
    r"(.*)$"
)


# ============================================================
# Parsing: Spike histogram
# ============================================================

def parse_histogram(path):
    histogram = defaultdict(int)
    found_marker = False
    declared_size = None

    with open(path, "r", errors="replace") as f:
        for line in f:
            if "PC Histogram size:" in line:
                found_marker = True

                match = HISTOGRAM_SIZE_RE.search(line)
                if match:
                    declared_size = int(match.group(1))

                continue

            if not found_marker:
                continue

            match = HISTOGRAM_RE.match(line)

            if match:
                pc = int(match.group(1), 16)
                count = int(match.group(2))
                histogram[pc] += count

    if not found_marker:
        raise ValueError(
            f"Cannot find 'PC Histogram size:' in {path}"
        )

    if not histogram:
        raise ValueError(
            f"No histogram entries found in {path}"
        )

    return dict(histogram), declared_size


# ============================================================
# Parsing: Debug mailbox
# ============================================================

def parse_mailbox(path):
    fields = {}
    output_parts = []
    reading_output = False

    known_fields = {
        "magic",
        "status",
        "stage",
        "error_code",
        "top1",
        "output_count",
        "output",
    }

    with open(path, "r", errors="replace") as f:
        for raw_line in f:
            line = raw_line.strip()

            if not line:
                continue

            # Parse mailbox key-value fields.
            if "=" in line:
                key, value = line.split("=", 1)
                key = key.strip()

                if key in known_fields:
                    reading_output = (key == "output")

                    if reading_output:
                        output_parts.append(value.strip())
                    else:
                        fields[key] = value.strip()

                    continue

            # The output CSV is stored on the line after "output=".
            if reading_output:
                output_parts.append(line)

    required = [
        "magic",
        "status",
        "stage",
        "error_code",
        "top1",
        "output_count",
    ]

    missing = [key for key in required if key not in fields]

    if missing:
        raise ValueError(
            f"Missing mailbox fields in {path}: {missing}"
        )

    if not any(part.strip() for part in output_parts):
        raise ValueError(
            f"Mailbox output is empty in {path}"
        )

    magic = int(fields["magic"], 0)
    status = int(fields["status"], 0)
    stage = int(fields["stage"], 0)
    error_code = int(fields["error_code"], 0)
    top1 = int(fields["top1"], 0)
    output_count = int(fields["output_count"], 0)

    output_text = ",".join(
        part for part in output_parts if part.strip()
    )

    # Reject malformed CSV elements instead of silently ignoring them.
    tokens = output_text.split(",")

    scores = []

    for index, token in enumerate(tokens):
        token = token.strip()

        if not token:
            raise ValueError(
                f"Empty output element at position {index} in {path}"
            )

        try:
            scores.append(int(token, 10))
        except ValueError as exc:
            raise ValueError(
                f"Invalid output value at position {index}: "
                f"{token!r} in {path}"
            ) from exc

    return {
        "magic": magic,
        "status": status,
        "stage": stage,
        "error_code": error_code,
        "top1": top1,
        "output_count": output_count,
        "scores": scores,
    }


def validate_mailbox(mailbox, expected_elements):
    errors = []

    if mailbox["magic"] != DEBUG_MAGIC:
        errors.append("Invalid debug mailbox magic")

    if mailbox["status"] != DEBUG_STATUS_PASS:
        errors.append(
            f"Inference status is {mailbox['status']}, expected PASS"
        )

    if mailbox["stage"] != DEBUG_STAGE_COMPLETE:
        errors.append(
            f"Inference stage is {mailbox['stage']}, expected COMPLETE"
        )

    if mailbox["error_code"] != 0:
        errors.append(
            f"Inference error_code is {mailbox['error_code']}"
        )

    if mailbox["output_count"] != expected_elements:
        errors.append(
            f"Mailbox output_count is {mailbox['output_count']}, "
            f"expected {expected_elements}"
        )

    if len(mailbox["scores"]) != expected_elements:
        errors.append(
            f"Parsed output contains {len(mailbox['scores'])} elements, "
            f"expected {expected_elements}"
        )

    for index, value in enumerate(mailbox["scores"]):
        if value < -128 or value > 127:
            errors.append(
                f"Output[{index}]={value} is outside INT8 range"
            )
            break

    if len(mailbox["scores"]) == expected_elements:
        actual_top1 = max(
            range(expected_elements),
            key=lambda i: mailbox["scores"][i]
        )

        if actual_top1 != mailbox["top1"]:
            errors.append(
                f"Mailbox top1={mailbox['top1']}, "
                f"but output tensor top1={actual_top1}"
            )

    return errors


# ============================================================
# Parsing: Disassembly
# ============================================================

def parse_disassembly(path):
    instructions = {}

    with open(path, "r", errors="replace") as f:
        for line in f:
            match = DISASM_RE.match(line)

            if not match:
                continue

            pc = int(match.group(1), 16)
            machine_words = match.group(2).split()
            mnemonic = match.group(3)
            operands = match.group(4).strip()

            assembly = f"{mnemonic} {operands}".strip()

            # Recognize custom R4 instructions by encoding.
            for word in machine_words:
                if len(word) != 8:
                    continue

                encoding = int(word, 16)

                for custom_name, custom_match, custom_mask in CUSTOM_INSTRUCTIONS:
                    if (encoding & custom_mask) == custom_match:
                        mnemonic = custom_name
                        assembly = (
                            f"{custom_name} "
                            f"(encoding=0x{encoding:08x})"
                        )
                        break

            instructions[pc] = (mnemonic, assembly)

    return instructions


# ============================================================
# Analysis
# ============================================================

def analyze(histogram, disassembly, declared_size):
    total = sum(histogram.values())

    mapped_count = 0
    unmapped_count = 0

    mnemonic_counts = defaultdict(int)

    for pc, count in histogram.items():
        if pc in disassembly:
            mnemonic, _ = disassembly[pc]

            mapped_count += count
            mnemonic_counts[mnemonic] += count
        else:
            unmapped_count += count

    top50 = sorted(
        histogram.items(),
        key=lambda x: (-x[1], x[0])
    )[:50]

    return {
        "total": total,
        "unique_pcs": len(histogram),
        "declared_size": declared_size,
        "mapped_count": mapped_count,
        "unmapped_count": unmapped_count,
        "mapped_percentage": (
            mapped_count / total * 100 if total else 0
        ),
        "mnemonic_counts": dict(mnemonic_counts),
        "top50": top50,
        "disassembly": disassembly,
    }


def percentage_change(a, b):
    if a == 0:
        return "N/A"

    return f"{(b - a) / a * 100:+.4f}%"


def load_variant(hist_path, dis_path, mailbox_path):
    histogram, declared_size = parse_histogram(hist_path)
    disassembly = parse_disassembly(dis_path)
    mailbox = parse_mailbox(mailbox_path)

    result = analyze(
        histogram,
        disassembly,
        declared_size
    )

    mailbox_errors = validate_mailbox(
        mailbox,
        EXPECTED_OUTPUT_ELEMENTS
    )

    return result, mailbox, mailbox_errors


# ============================================================
# Summary formatting
# ============================================================

def write_mailbox_summary(f, mailbox, errors):
    f.write("[Inference Output]\n")
    f.write("-" * 75 + "\n")

    f.write(f"Mailbox magic       : 0x{mailbox['magic']:08x}\n")
    f.write(f"Inference status    : {mailbox['status']}\n")
    f.write(f"Inference stage     : {mailbox['stage']}\n")
    f.write(f"Error code          : {mailbox['error_code']}\n")
    f.write(f"Top-1 index         : {mailbox['top1']}\n")
    f.write(f"Mailbox output count: {mailbox['output_count']}\n")
    f.write(f"Parsed output count : {len(mailbox['scores'])}\n")

    f.write(
        f"Output validation   : "
        f"{'PASS' if not errors else 'FAIL'}\n"
    )

    if errors:
        for error in errors:
            f.write(f"  ERROR: {error}\n")

    f.write("\n")


def write_summary(result, mailbox, mailbox_errors,
                  output_path, name):

    output_path = Path(output_path)
    output_path.parent.mkdir(parents=True, exist_ok=True)

    with open(output_path, "w") as f:
        f.write("=" * 75 + "\n")
        f.write(f"{name} SPIKE SUMMARY\n")
        f.write("=" * 75 + "\n\n")

        f.write("[1] Overall Statistics\n")
        f.write("-" * 75 + "\n")

        f.write(
            f"Dynamic instruction count : "
            f"{result['total']:,}\n"
        )

        f.write(
            f"Unique PCs                : "
            f"{result['unique_pcs']:,}\n"
        )

        declared = result["declared_size"]

        f.write(
            f"Declared histogram size   : "
            f"{declared:,}\n" if declared is not None
            else "Declared histogram size   : N/A\n"
        )

        f.write(
            f"Mapped execution count    : "
            f"{result['mapped_count']:,}\n"
        )

        f.write(
            f"Unmapped execution count  : "
            f"{result['unmapped_count']:,}\n"
        )

        f.write(
            f"Mapped percentage        : "
            f"{result['mapped_percentage']:.4f}%\n\n"
        )

        f.write("[2] Top 50 PCs\n")
        f.write("-" * 75 + "\n")

        f.write(
            f"{'Rank':<6}{'PC':<20}{'Count':>18}"
            f"{'Percentage':>14}  Assembly\n"
        )

        f.write("-" * 130 + "\n")

        for rank, (pc, count) in enumerate(result["top50"], 1):
            percentage = (
                count / result["total"] * 100
                if result["total"] else 0
            )

            if pc in result["disassembly"]:
                _, assembly = result["disassembly"][pc]
            else:
                assembly = "<UNMAPPED>"

            f.write(
                f"{rank:<6}0x{pc:016x}  "
                f"{count:>18,}{percentage:>13.4f}%"
                f"  {assembly}\n"
            )

        f.write("\n[3] Dynamic Instruction Mix (Mapped PCs)\n")
        f.write("-" * 75 + "\n")

        f.write(
            f"{'Mnemonic':<18}{'Dynamic Count':>20}"
            f"{'Percentage':>15}\n"
        )

        f.write("-" * 55 + "\n")

        sorted_mix = sorted(
            result["mnemonic_counts"].items(),
            key=lambda x: -x[1]
        )

        for mnemonic, count in sorted_mix:
            percentage = (
                count / result["mapped_count"] * 100
                if result["mapped_count"] else 0
            )

            f.write(
                f"{mnemonic:<18}{count:>20,}"
                f"{percentage:>14.4f}%\n"
            )

        f.write("\n")
        write_mailbox_summary(f, mailbox, mailbox_errors)


# ============================================================
# Comparison
# ============================================================

def write_comparison(a_name, b_name,
                     result_a, result_b,
                     mailbox_a, mailbox_b,
                     errors_a, errors_b,
                     output_path):

    output_path = Path(output_path)
    output_path.parent.mkdir(parents=True, exist_ok=True)

    scores_a = mailbox_a["scores"]
    scores_b = mailbox_b["scores"]

    valid_a = not errors_a
    valid_b = not errors_b

    with open(output_path, "w") as f:
        f.write("=" * 85 + "\n")
        f.write(f"{a_name} vs {b_name} SPIKE COMPARISON\n")
        f.write("=" * 85 + "\n\n")

        f.write("[1] Overall Statistics\n")
        f.write("-" * 85 + "\n")

        metrics = [
            ("Dynamic instruction count", "total"),
            ("Unique PCs", "unique_pcs"),
            ("Mapped execution count", "mapped_count"),
            ("Unmapped execution count", "unmapped_count"),
        ]

        f.write(
            f"{'Metric':<32}{a_name:>20}"
            f"{b_name:>20}{'Change':>15}\n"
        )

        f.write("-" * 90 + "\n")

        for label, key in metrics:
            va = result_a[key]
            vb = result_b[key]

            f.write(
                f"{label:<32}{va:>20,}{vb:>20,}"
                f"{percentage_change(va, vb):>15}\n"
            )

        f.write(
            f"\n{'Mapped percentage':<32}"
            f"{result_a['mapped_percentage']:>19.4f}%"
            f"{result_b['mapped_percentage']:>19.4f}%\n\n"
        )

        f.write("[2] Dynamic Instruction Mix Comparison\n")
        f.write("-" * 85 + "\n")

        mix_a = result_a["mnemonic_counts"]
        mix_b = result_b["mnemonic_counts"]

        all_mnemonics = sorted(
            set(mix_a) | set(mix_b),
            key=lambda m: -(
                mix_a.get(m, 0) + mix_b.get(m, 0)
            )
        )

        f.write(
            f"{'Mnemonic':<16}{a_name + ' Count':>18}"
            f"{b_name + ' Count':>18}"
            f"{a_name + ' %':>12}{b_name + ' %':>12}"
            f"{'Count Change':>16}\n"
        )

        f.write("-" * 95 + "\n")

        for mnemonic in all_mnemonics:
            ca = mix_a.get(mnemonic, 0)
            cb = mix_b.get(mnemonic, 0)

            pa = (
                ca / result_a["mapped_count"] * 100
                if result_a["mapped_count"] else 0
            )

            pb = (
                cb / result_b["mapped_count"] * 100
                if result_b["mapped_count"] else 0
            )

            f.write(
                f"{mnemonic:<16}{ca:>18,}{cb:>18,}"
                f"{pa:>11.4f}%{pb:>11.4f}%"
                f"{percentage_change(ca, cb):>16}\n"
            )

        f.write("\n[3] Inference Output Validation\n")
        f.write("-" * 85 + "\n")

        f.write(
            f"{a_name} validation: "
            f"{'PASS' if valid_a else 'FAIL'}\n"
        )

        f.write(
            f"{b_name} validation: "
            f"{'PASS' if valid_b else 'FAIL'}\n\n"
        )

        for name, errors in [
            (a_name, errors_a),
            (b_name, errors_b),
        ]:
            if errors:
                f.write(f"{name} errors:\n")

                for error in errors:
                    f.write(f"  - {error}\n")

                f.write("\n")

        if valid_a and valid_b:
            differences = [
                (i, scores_a[i], scores_b[i])
                for i in range(EXPECTED_OUTPUT_ELEMENTS)
                if scores_a[i] != scores_b[i]
            ]

            f.write(
                f"Output tensors identical : "
                f"{'YES' if not differences else 'NO'}\n"
            )

            f.write(
                f"Different elements       : "
                f"{len(differences)}\n"
            )

            f.write(
                f"Identical elements       : "
                f"{EXPECTED_OUTPUT_ELEMENTS - len(differences)}\n"
            )

            if differences:
                f.write("\nDifferent output elements:\n")

                f.write(
                    f"{'Index':<12}{a_name + ' Value':>18}"
                    f"{b_name + ' Value':>18}{'Delta':>15}\n"
                )

                f.write("-" * 63 + "\n")

                for index, value_a, value_b in differences:
                    f.write(
                        f"{index:<12}{value_a:>18}"
                        f"{value_b:>18}{value_b - value_a:>15}\n"
                    )

        else:
            f.write(
                "Output tensors identical : "
                "NOT CHECKED (invalid inference output)\n"
            )


# ============================================================
# CLI
# ============================================================

def add_common_arguments(parser):
    parser.add_argument("--name", required=True)
    parser.add_argument("--hist", required=True)
    parser.add_argument("--dis", required=True)
    parser.add_argument("--mailbox", required=True)


def main():
    parser = argparse.ArgumentParser(
        description="Analyze and compare Spike inference results."
    )

    subparsers = parser.add_subparsers(
        dest="command",
        required=True
    )

    # Single-version summary
    summary_parser = subparsers.add_parser(
        "summary",
        help="Generate summary for one Spike version."
    )

    add_common_arguments(summary_parser)

    summary_parser.add_argument(
        "--summary",
        required=True
    )

    # Two-version comparison
    compare_parser = subparsers.add_parser(
        "compare",
        help="Compare two existing Spike results."
    )

    compare_parser.add_argument("--a-name", required=True)
    compare_parser.add_argument("--a-hist", required=True)
    compare_parser.add_argument("--a-dis", required=True)
    compare_parser.add_argument("--a-mailbox", required=True)

    compare_parser.add_argument("--b-name", required=True)
    compare_parser.add_argument("--b-hist", required=True)
    compare_parser.add_argument("--b-dis", required=True)
    compare_parser.add_argument("--b-mailbox", required=True)

    compare_parser.add_argument(
        "--comparison",
        required=True
    )

    args = parser.parse_args()

    try:
        if args.command == "summary":
            print(f"Analyzing {args.name}...")

            result, mailbox, errors = load_variant(
                args.hist,
                args.dis,
                args.mailbox
            )

            write_summary(
                result,
                mailbox,
                errors,
                args.summary,
                args.name
            )

            print(f"Dynamic instructions: {result['total']:,}")
            print(f"Unique PCs: {result['unique_pcs']:,}")
            print(
                f"Mapped execution: "
                f"{result['mapped_percentage']:.4f}%"
            )
            print(
                f"Output validation: "
                f"{'PASS' if not errors else 'FAIL'}"
            )
            print(f"Summary: {args.summary}")

            if errors:
                for error in errors:
                    print(f"ERROR: {error}")

                return 1

            return 0

        if args.command == "compare":
            print(
                f"Comparing {args.a_name} and {args.b_name}..."
            )

            result_a, mailbox_a, errors_a = load_variant(
                args.a_hist,
                args.a_dis,
                args.a_mailbox
            )

            result_b, mailbox_b, errors_b = load_variant(
                args.b_hist,
                args.b_dis,
                args.b_mailbox
            )

            write_comparison(
                args.a_name,
                args.b_name,
                result_a,
                result_b,
                mailbox_a,
                mailbox_b,
                errors_a,
                errors_b,
                args.comparison
            )

            print(
                f"{args.a_name} dynamic instructions: "
                f"{result_a['total']:,}"
            )

            print(
                f"{args.b_name} dynamic instructions: "
                f"{result_b['total']:,}"
            )

            print(
                "Dynamic instruction change: "
                f"{percentage_change(result_a['total'], result_b['total'])}"
            )

            if errors_a or errors_b:
                print("Inference output validation: FAIL")

                for error in errors_a + errors_b:
                    print(f"ERROR: {error}")

                print(f"Comparison: {args.comparison}")
                return 1

            scores_a = mailbox_a["scores"]
            scores_b = mailbox_b["scores"]

            differences = [
                i for i in range(EXPECTED_OUTPUT_ELEMENTS)
                if scores_a[i] != scores_b[i]
            ]

            print(
                f"Different output elements: {len(differences)}"
            )

            print(
                "Output tensors identical: "
                f"{'YES' if not differences else 'NO'}"
            )

            print(f"Comparison: {args.comparison}")

            return 0 if not differences else 1

    except (OSError, ValueError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 1

    return 1


if __name__ == "__main__":
    sys.exit(main())