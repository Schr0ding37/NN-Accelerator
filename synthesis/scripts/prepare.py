
#!/usr/bin/env python3

import os
import shutil
import subprocess
import sys

from pathlib import Path


EXPECTED_COMMITS = {
    "B0": "17fdb7ec8c6076863bd8e3bc00e0adc6367b05cf",
    "X1": "11ae59362e49c0a750ed877b058d32cf9eb356c0",
}

DESIGN = "wallypipelinedcore"


def fail(message):
    print(f"ERROR: {message}", file=sys.stderr)
    sys.exit(1)


def run(command, cwd=None, env=None):
    result = subprocess.run(
        command,
        cwd=cwd,
        env=env,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )

    if result.returncode != 0:
        print(result.stdout)
        fail(f"Command failed: {' '.join(map(str, command))}")

    return result.stdout.strip()


def copy_sources(cvw_root, hdl_dir):

    # Shared configuration headers
    shared_dir = cvw_root / "config" / "shared"

    if not shared_dir.is_dir():
        fail(f"Missing shared configuration directory: {shared_dir}")

    shared_headers = sorted(shared_dir.glob("*.vh"))

    if not shared_headers:
        fail("No shared configuration headers found")

    for source in shared_headers:
        shutil.copy2(source, hdl_dir / source.name)

    # RV64IMC configuration
    config_file = (
        cvw_root / "config" / "rv64imc" / "config.vh"
    )

    if not config_file.is_file():
        fail(f"Missing configuration: {config_file}")

    shutil.copy2(config_file, hdl_dir / "config.vh")

    # RTL source collection: follow CV-Wally synthDC source patterns
    cvw_package = cvw_root / "src" / "cvw.sv"

    if not cvw_package.is_file():
        fail(f"Missing CVW package: {cvw_package}")

    source_files = [cvw_package]

    source_files.extend(
        sorted((cvw_root / "src").glob("*/*.sv"))
    )

    source_files.extend(
        sorted((cvw_root / "src").glob("*/*/*.sv"))
    )

    source_files = list(dict.fromkeys(source_files))

    for source in source_files:
        if not source.is_file():
            fail(f"RTL source does not exist: {source}")

        shutil.copy2(source, hdl_dir / source.name)

    return source_files


def generate_wrapper(cvw_root, hdl_dir):

    wrapper_generator = (
        cvw_root / "synthDC" / "scripts" / "wrapperGen.py"
    )

    if not wrapper_generator.is_file():
        fail(f"Missing wrapper generator: {wrapper_generator}")

    env = os.environ.copy()
    env["WALLY"] = str(cvw_root)

    run(
        [
            sys.executable,
            str(wrapper_generator),
            DESIGN,
            str(hdl_dir),
        ],
        cwd=cvw_root,
        env=env,
    )

    wrapper = hdl_dir / f"{DESIGN}wrapper.sv"

    if not wrapper.is_file():
        fail(f"Wrapper generation failed: {wrapper}")

    return wrapper


def main():

    if len(sys.argv) != 4:
        fail(
            "Usage: prepare.py "
            "<B0|X1> <CVW_ROOT> <WORK_DIR>"
        )

    variant = sys.argv[1]
    cvw_root = Path(sys.argv[2]).resolve()
    work_dir = Path(sys.argv[3]).resolve()

    if variant not in EXPECTED_COMMITS:
        fail(f"Unknown variant: {variant}")

    if not cvw_root.is_dir():
        fail(f"CV-Wally worktree not found: {cvw_root}")

    actual_commit = run(
        ["git", "rev-parse", "HEAD"],
        cwd=cvw_root,
    )

    expected_commit = EXPECTED_COMMITS[variant]

    if actual_commit != expected_commit:
        fail(
            f"{variant} commit mismatch\n"
            f"Expected: {expected_commit}\n"
            f"Actual:   {actual_commit}"
        )

    print(f"Variant: {variant}")
    print(f"CV-Wally commit: {actual_commit}")

    # Only remove generated synthesis workspace.
    # Never modify CV-Wally worktrees.
    if work_dir.exists():
        shutil.rmtree(work_dir)

    hdl_dir = work_dir / "hdl"
    hdl_dir.mkdir(parents=True)

    source_files = copy_sources(cvw_root, hdl_dir)

    wrapper = generate_wrapper(cvw_root, hdl_dir)

    # Build deterministic source list.
    copied_sources = sorted(hdl_dir.glob("*.sv"))

    cvw_hdl = hdl_dir / "cvw.sv"

    if cvw_hdl not in copied_sources:
        fail("cvw.sv missing from prepared HDL directory")

    copied_sources.remove(cvw_hdl)

    source_list = [cvw_hdl] + copied_sources

    if wrapper not in source_list:
        fail("Generated wrapper missing from source list")

    source_list_file = work_dir / "source_list.txt"

    source_list_file.write_text(
        "\n".join(str(p.resolve()) for p in source_list) + "\n"
    )

    metadata = work_dir / "source_metadata.txt"

    metadata.write_text(
        f"variant={variant}\n"
        f"commit={actual_commit}\n"
        f"design={DESIGN}\n"
        f"source_count={len(source_list)}\n"
    )

    print(f"Copied RTL source count: {len(source_files)}")
    print(f"Prepared HDL source count: {len(source_list)}")
    print(f"Generated wrapper: {wrapper}")
    print("Preparation completed.")


if __name__ == "__main__":
    main()



