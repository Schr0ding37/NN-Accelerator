#!/usr/bin/env python3

import argparse
import csv
import sys
from collections import defaultdict
from pathlib import Path


def load_model_operators(model_path):
    try:
        import tflite
    except ImportError as exc:
        raise RuntimeError(
            "Missing Python package 'tflite'. "
            "Install it with: pip install tflite"
        ) from exc

    model_data = Path(model_path).read_bytes()
    model = tflite.Model.GetRootAsModel(model_data, 0)

    builtin_names = {
        value: name
        for name, value in vars(tflite.BuiltinOperator).items()
        if name.isupper() and isinstance(value, int)
    }

    operators = {}

    for subgraph_id in range(model.SubgraphsLength()):
        subgraph = model.Subgraphs(subgraph_id)

        for operator_id in range(subgraph.OperatorsLength()):
            operator = subgraph.Operators(operator_id)
            opcode = model.OperatorCodes(operator.OpcodeIndex())

            builtin_code = opcode.BuiltinCode()
            custom_code = opcode.CustomCode()

            if custom_code:
                operator_name = custom_code.decode("utf-8")
            else:
                operator_name = builtin_names.get(
                    builtin_code,
                    f"BUILTIN_{builtin_code}"
                )

            operators[(subgraph_id, operator_id)] = {
                "builtin_code": builtin_code,
                "operator_name": operator_name,
                "version": opcode.Version(),
            }

    return operators


def dump_operators(model_path, output_path):
    operators = load_model_operators(model_path)

    output = Path(output_path)
    output.parent.mkdir(parents=True, exist_ok=True)

    with output.open("w", newline="") as file:
        writer = csv.writer(file)
        writer.writerow([
            "subgraph_id",
            "operator_id",
            "builtin_code",
            "operator_name",
            "version",
        ])

        for (subgraph_id, operator_id), info in operators.items():
            writer.writerow([
                subgraph_id,
                operator_id,
                info["builtin_code"],
                info["operator_name"],
                info["version"],
            ])

    print(f"Operators: {len(operators)}")
    print(f"Output: {output}")


def summarize_spike(profile_path, model_path,
                    invocations_path, summary_path):
    operators = load_model_operators(model_path)

    pending = {}
    invocations = []

    with open(profile_path, newline="") as file:
        reader = csv.DictReader(file)

        required = {
            "subgraph_id",
            "operator_id",
            "builtin_code",
            "event",
            "retired_instructions",
        }

        if not required.issubset(reader.fieldnames or []):
            raise RuntimeError(
                f"Invalid Spike profile CSV. "
                f"Required columns: {sorted(required)}"
            )

        for row in reader:
            key = (
                int(row["subgraph_id"]),
                int(row["operator_id"]),
            )

            event = row["event"].strip().upper()
            builtin_code = int(row["builtin_code"])
            retired = int(row["retired_instructions"])

            if key not in operators:
                raise RuntimeError(
                    f"Operator {key} does not exist in the TFLite model"
                )

            model_info = operators[key]

            if builtin_code != model_info["builtin_code"]:
                raise RuntimeError(
                    f"Builtin code mismatch for operator {key}: "
                    f"Spike={builtin_code}, "
                    f"TFLite={model_info['builtin_code']}"
                )

            if event == "BEGIN":
                if key in pending:
                    raise RuntimeError(
                        f"Duplicate BEGIN event for operator {key}"
                    )

                pending[key] = retired

            elif event == "END":
                if key not in pending:
                    raise RuntimeError(
                        f"END event without BEGIN for operator {key}"
                    )

                begin = pending.pop(key)
                delta = retired - begin

                if delta < 0:
                    raise RuntimeError(
                        f"Negative instruction count for operator {key}"
                    )

                invocations.append({
                    "subgraph_id": key[0],
                    "operator_id": key[1],
                    "builtin_code": builtin_code,
                    "operator_name": model_info["operator_name"],
                    "retired_instructions": delta,
                })

            else:
                raise RuntimeError(f"Unknown event type: {event}")

    if pending:
        raise RuntimeError(
            f"Unmatched BEGIN events: {sorted(pending.keys())}"
        )

    if not invocations:
        raise RuntimeError("No completed operator invocations found")

    invocations_path = Path(invocations_path)
    summary_path = Path(summary_path)

    invocations_path.parent.mkdir(parents=True, exist_ok=True)
    summary_path.parent.mkdir(parents=True, exist_ok=True)

    with invocations_path.open("w", newline="") as file:
        fields = [
            "subgraph_id",
            "operator_id",
            "builtin_code",
            "operator_name",
            "retired_instructions",
        ]

        writer = csv.DictWriter(file, fieldnames=fields)
        writer.writeheader()
        writer.writerows(invocations)

    grouped = defaultdict(lambda: {
        "execution_count": 0,
        "total_retired_instructions": 0,
    })

    for invocation in invocations:
        key = (
            invocation["builtin_code"],
            invocation["operator_name"],
        )

        grouped[key]["execution_count"] += 1
        grouped[key]["total_retired_instructions"] += (
            invocation["retired_instructions"]
        )

    with summary_path.open("w", newline="") as file:
        fields = [
            "builtin_code",
            "operator_name",
            "execution_count",
            "total_retired_instructions",
        ]

        writer = csv.DictWriter(file, fieldnames=fields)
        writer.writeheader()

        for (builtin_code, operator_name), stats in sorted(grouped.items()):
            writer.writerow({
                "builtin_code": builtin_code,
                "operator_name": operator_name,
                **stats,
            })

    print(f"Operator invocations: {len(invocations)}")
    print(f"Operator types: {len(grouped)}")
    print(f"Invocation report: {invocations_path}")
    print(f"Summary report: {summary_path}")


def main():
    parser = argparse.ArgumentParser()
    subparsers = parser.add_subparsers(dest="command", required=True)

    dump_parser = subparsers.add_parser("dump-operators")
    dump_parser.add_argument("--model", required=True)
    dump_parser.add_argument("--output", required=True)

    summary_parser = subparsers.add_parser("summarize-spike")
    summary_parser.add_argument("--profile", required=True)
    summary_parser.add_argument("--model", required=True)
    summary_parser.add_argument("--invocations", required=True)
    summary_parser.add_argument("--summary", required=True)

    args = parser.parse_args()

    try:
        if args.command == "dump-operators":
            dump_operators(args.model, args.output)

        elif args.command == "summarize-spike":
            summarize_spike(
                args.profile,
                args.model,
                args.invocations,
                args.summary,
            )

    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())