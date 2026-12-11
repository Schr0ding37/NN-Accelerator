
#!/usr/bin/env python3

import argparse
import hashlib
from pathlib import Path

import flatbuffers
import numpy as np
from tensorflow.lite.python import schema_py_generated as schema


ALIGNMENT = 8
ARRAY_ALIGNMENT = 16


def repack_model(input_data: bytes) -> bytes:
    model = schema.Model.GetRootAsModel(input_data, 0)
    model_obj = schema.ModelT.InitFromObj(model)

    builder = flatbuffers.Builder(len(input_data) + 1024)

    # Force BufferT.Pack() to use BufferStartDataVector().
    for buffer in model_obj.buffers:
        if isinstance(buffer.data, np.ndarray):
            buffer.data = buffer.data.tobytes()

    original_func = schema.BufferStartDataVector

    def aligned_start_data_vector(builder, num_elems):
        return builder.StartVector(1, num_elems, ALIGNMENT)

    schema.BufferStartDataVector = aligned_start_data_vector

    try:
        root = model_obj.Pack(builder)
        builder.Finish(root, file_identifier=b"TFL3")
    finally:
        schema.BufferStartDataVector = original_func

    return bytes(builder.Output())


def verify_alignment(model_data: bytes) -> int:
    model = schema.Model.GetRootAsModel(model_data, 0)

    base = np.frombuffer(model_data, dtype=np.uint8).ctypes.data
    verified = 0

    for i in range(model.BuffersLength()):
        data = model.Buffers(i).DataAsNumpy()

        if not isinstance(data, np.ndarray) or data.size == 0:
            continue

        offset = data.ctypes.data - base

        if offset % ALIGNMENT != 0:
            raise RuntimeError(
                f"Buffer {i}: offset {offset} is not "
                f"{ALIGNMENT}-byte aligned"
            )

        verified += 1

    return verified


def write_header(data: bytes, output: Path, symbol: str):
    digest = hashlib.sha256(data).hexdigest()

    lines = [
        "#pragma once",
        "",
        "#include <cstddef>",
        "#include <cstdint>",
        "",
        f"alignas({ARRAY_ALIGNMENT})",
        f"inline constexpr std::uint8_t {symbol}[] = {{",
    ]

    for i in range(0, len(data), 12):
        chunk = data[i:i + 12]
        values = ", ".join(f"0x{x:02x}" for x in chunk)
        lines.append(f"    {values},")

    lines.extend([
        "};",
        "",
        f"inline constexpr std::size_t {symbol}_size = sizeof({symbol});",
        f'inline constexpr char {symbol}_sha256[] = "{digest}";',
        "",
    ])

    output.write_text("\n".join(lines), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("input", type=Path)
    parser.add_argument("-o", "--output", type=Path,
                        default=Path("model_data.h"))
    parser.add_argument("--symbol", default="g_model_data")
    args = parser.parse_args()

    original = args.input.read_bytes()

    if len(original) < 8 or original[4:8] != b"TFL3":
        raise ValueError("Invalid TFLite FlatBuffer")

    converted = repack_model(original)
    verified = verify_alignment(converted)

    write_header(converted, args.output, args.symbol)

    print(f"Input size:       {len(original):,} bytes")
    print(f"Output size:      {len(converted):,} bytes")
    print(f"Verified buffers: {verified}")
    print(f"Buffer alignment: {ALIGNMENT}-byte")
    print(f"C++ array:        alignas({ARRAY_ALIGNMENT})")
    print(f"SHA256:           {hashlib.sha256(converted).hexdigest()}")
    print(f"Output:           {args.output}")


if __name__ == "__main__":
    main()


# python3 convert_tflite_to_header.py resnet18_int8_channelwise.tflite -o model_data.h
