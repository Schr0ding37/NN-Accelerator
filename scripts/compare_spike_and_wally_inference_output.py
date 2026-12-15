#!/usr/bin/env python3

import argparse
import re
import struct
import sys

from pathlib import Path


# ============================================================
# Configuration
# ============================================================

DEBUG_MAGIC = 0x44424731

DEBUG_STATUS_PASS = 2
DEBUG_STAGE_COMPLETE = 8

DEBUG_MAX_OUTPUTS = 1000

DEBUG_HEADER_SIZE = 48


# ============================================================
# Wally Debug Mailbox Parser
# ============================================================

def parse_wally(path):

    content = Path(path).read_text()

    # --------------------------------------------------------
    # Extract hex dump
    # --------------------------------------------------------

    raw = bytearray()

    for line in content.splitlines():

        match = re.match(
            r"^\s*[0-9a-fA-F]{4,8}:\s*(.*)$",
            line
        )

        if not match:
            continue

        hex_data = match.group(1)

        values = re.findall(
            r"(?<![0-9a-fA-F])[0-9a-fA-F]{2}(?![0-9a-fA-F])",
            hex_data
        )

        raw.extend(int(value, 16) for value in values)

    # --------------------------------------------------------
    # Validate mailbox size
    # --------------------------------------------------------

    expected_size = DEBUG_HEADER_SIZE + DEBUG_MAX_OUTPUTS

    if len(raw) != expected_size:
        raise ValueError(
            f"Wally mailbox size mismatch: "
            f"expected {expected_size} bytes, "
            f"got {len(raw)} bytes"
        )

    # --------------------------------------------------------
    # Parse header (Little-endian)
    # --------------------------------------------------------

    magic, status, stage, error_code = struct.unpack_from(
        "<QQQQ",
        raw,
        0
    )

    top1, output_count = struct.unpack_from(
        "<qq",
        raw,
        32
    )

    # --------------------------------------------------------
    # Parse signed INT8 output
    # --------------------------------------------------------

    output = list(
        struct.unpack_from(
            f"<{output_count}b",
            raw,
            DEBUG_HEADER_SIZE
        )
    )

    return {
        "magic": magic,
        "status": status,
        "stage": stage,
        "error_code": error_code,
        "top1": top1,
        "output_count": output_count,
        "output": output,
    }


# ============================================================
# Spike Debug Mailbox Parser
# ============================================================

def parse_spike(path):

    content = Path(path).read_text()

    result = {}

    output_match = re.search(
        r"(?m)^output=\s*\n?(.*)$",
        content,
        re.DOTALL
    )

    if not output_match:
        raise ValueError("Cannot find Spike output field")

    # --------------------------------------------------------
    # Parse header fields
    # --------------------------------------------------------

    for key in [
        "magic",
        "status",
        "stage",
        "error_code",
        "top1",
        "output_count",
    ]:

        match = re.search(
            rf"(?m)^{key}=(\S+)",
            content
        )

        if not match:
            raise ValueError(
                f"Cannot find Spike field: {key}"
            )

        value = match.group(1)

        if key == "magic":
            result[key] = int(value, 16)
        else:
            result[key] = int(value)

    # --------------------------------------------------------
    # Parse output
    # --------------------------------------------------------

    output_text = output_match.group(1).strip()

    if output_text:
        result["output"] = [
            int(value)
            for value in output_text.split(",")
            if value.strip()
        ]
    else:
        result["output"] = []

    return result


# ============================================================
# Comparison
# ============================================================

def compare(wally, spike):

    print("=" * 65)
    print("Debug Mailbox Comparison: Wally vs Spike")
    print("=" * 65)

    # --------------------------------------------------------
    # Compare metadata
    # --------------------------------------------------------

    fields = [
        "magic",
        "status",
        "stage",
        "error_code",
        "top1",
        "output_count",
    ]

    metadata_ok = True

    print("\n[1] Metadata")

    for field in fields:

        w = wally[field]
        s = spike[field]

        passed = w == s

        if not passed:
            metadata_ok = False

        status = "PASS" if passed else "FAIL"

        print(
            f"  {field:15s} "
            f"Wally={w:>12} "
            f"Spike={s:>12} "
            f"[{status}]"
        )

    # --------------------------------------------------------
    # Validate execution status
    # --------------------------------------------------------

    print("\n[2] Execution Status")

    execution_ok = True

    checks = [
        ("Wally status", wally["status"] == DEBUG_STATUS_PASS),
        ("Spike status", spike["status"] == DEBUG_STATUS_PASS),

        ("Wally stage", wally["stage"] == DEBUG_STAGE_COMPLETE),
        ("Spike stage", spike["stage"] == DEBUG_STAGE_COMPLETE),

        ("Wally error", wally["error_code"] == 0),
        ("Spike error", spike["error_code"] == 0),
    ]

    for name, passed in checks:

        print(
            f"  {name:20s} "
            f"[{'PASS' if passed else 'FAIL'}]"
        )

        if not passed:
            execution_ok = False

    # --------------------------------------------------------
    # Compare output arrays
    # --------------------------------------------------------

    print("\n[3] Output Comparison")

    w_output = wally["output"]
    s_output = spike["output"]

    if len(w_output) != len(s_output):

        print("  FAIL: Output length mismatch")

        print(f"  Wally: {len(w_output)}")
        print(f"  Spike: {len(s_output)}")

        output_ok = False

    else:

        mismatches = []

        for i, (w, s) in enumerate(
            zip(w_output, s_output)
        ):

            if w != s:
                mismatches.append((i, w, s))

        output_ok = len(mismatches) == 0

        print(f"  Wally output count : {len(w_output)}")
        print(f"  Spike output count : {len(s_output)}")
        print(f"  Matching elements  : {len(w_output) - len(mismatches)}")
        print(f"  Mismatching elements: {len(mismatches)}")

        if mismatches:

            print("\n  First mismatches:")

            for index, w, s in mismatches[:20]:

                print(
                    f"    [{index:4d}] "
                    f"Wally={w:4d} "
                    f"Spike={s:4d} "
                    f"Delta={w-s:+4d}"
                )

            if len(mismatches) > 20:
                print(
                    f"\n    ... "
                    f"{len(mismatches) - 20} more mismatches"
                )

    # --------------------------------------------------------
    # Final result
    # --------------------------------------------------------

    print("\n" + "=" * 65)

    overall_ok = (
        metadata_ok
        and execution_ok
        and output_ok
    )

    if overall_ok:
        print("RESULT: PASS")
        print("Wally and Spike outputs are identical.")
    else:
        print("RESULT: FAIL")
        print("Wally and Spike outputs differ.")

    print("=" * 65)

    return overall_ok


# ============================================================
# Main
# ============================================================

def main():

    parser = argparse.ArgumentParser(
        description="Compare Wally and Spike INT8 inference outputs"
    )

    parser.add_argument(
        "wally",
        help="Path to Wally debug_mailbox.txt"
    )

    parser.add_argument(
        "spike",
        help="Path to Spike debug_mailbox.txt"
    )

    args = parser.parse_args()

    try:

        wally = parse_wally(args.wally)
        spike = parse_spike(args.spike)

        success = compare(wally, spike)

        sys.exit(0 if success else 1)

    except (ValueError, OSError, struct.error) as error:

        print(f"ERROR: {error}", file=sys.stderr)

        sys.exit(2)


if __name__ == "__main__":
    main()