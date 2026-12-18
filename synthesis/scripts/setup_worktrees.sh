#!/usr/bin/env bash

set -euo pipefail

# ============================================================
# Paths
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

CVW_REPO="$REPO_ROOT/third_party/cvw"

WORKSPACE_ROOT="$(dirname "$REPO_ROOT")"
WORKTREE_ROOT="$WORKSPACE_ROOT/NN-accelerator-cvw-worktrees"

# ============================================================
# Pinned commits
# ============================================================

CVW_BASE_COMMIT="9097906f21acd265aff5abb32035b9b6d98996ea"

B0_COMMIT="17fdb7ec8c6076863bd8e3bc00e0adc6367b05cf"
X1_COMMIT="11ae59362e49c0a750ed877b058d32cf9eb356c0"

# ============================================================
# Validate repository
# ============================================================

if ! git -C "$CVW_REPO" rev-parse --git-dir >/dev/null 2>&1; then
    echo "ERROR: CV-Wally submodule not found:"
    echo "  $CVW_REPO"
    exit 1
fi

ACTUAL_BASE="$(git -C "$CVW_REPO" rev-parse HEAD)"

if [[ "$ACTUAL_BASE" != "$CVW_BASE_COMMIT" ]]; then
    echo "ERROR: Unexpected CV-Wally submodule commit."
    echo "Expected: $CVW_BASE_COMMIT"
    echo "Actual:   $ACTUAL_BASE"
    exit 1
fi

echo "CV-Wally base commit verified."

# ============================================================
# Fetch commit history
# ============================================================

echo "Fetching CV-Wally repository..."

git -C "$CVW_REPO" fetch origin

# ============================================================
# Create or validate worktree
# ============================================================

mkdir -p "$WORKTREE_ROOT"

create_or_validate_worktree() {

    local name="$1"
    local commit="$2"
    local path="$WORKTREE_ROOT/$name"

    echo
    echo "===== $name ====="

    if ! git -C "$CVW_REPO" cat-file -e "$commit^{commit}" 2>/dev/null; then
        echo "ERROR: Commit unavailable: $commit"
        exit 1
    fi

    if [[ -e "$path" ]]; then

        if ! git -C "$path" rev-parse --show-toplevel >/dev/null 2>&1; then
            echo "ERROR: Existing path is not a Git worktree:"
            echo "  $path"
            exit 1
        fi

        local actual
        actual="$(git -C "$path" rev-parse HEAD)"

        if [[ "$actual" != "$commit" ]]; then
            echo "ERROR: Existing worktree commit mismatch."
            echo "Path:     $path"
            echo "Expected: $commit"
            echo "Actual:   $actual"
            exit 1
        fi

        echo "Existing worktree verified: $path"

    else

        echo "Creating worktree: $path"

        git -C "$CVW_REPO" worktree add \
            --detach \
            "$path" \
            "$commit"

    fi
}

create_or_validate_worktree B0 "$B0_COMMIT"
create_or_validate_worktree X1 "$X1_COMMIT"

echo
echo "===== Worktree summary ====="

git -C "$CVW_REPO" worktree list

echo
echo "Worktree setup completed."


