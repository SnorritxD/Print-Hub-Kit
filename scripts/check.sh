#!/usr/bin/env bash
# shellcheck disable=SC2329

set -uo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR" || exit 1

PASS=0
FAIL=0

run_check() {
    local name="$1"
    shift

    printf '\n========== %s ==========\n' "$name"

    if "$@"; then
        printf 'PASS: %s\n' "$name"
        ((PASS += 1))
    else
        printf 'FAIL: %s\n' "$name"
        ((FAIL += 1))
    fi
}

check_dependencies() {
    local missing=0

    for tool in shellcheck yamllint check-jsonschema docker find; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            echo "Missing required tool: $tool"
            missing=1
        fi
    done

    if ! docker compose version >/dev/null 2>&1; then
        echo "Docker Compose v2 is not available."
        missing=1
    fi

    return "$missing"
}

check_shellcheck() {
    local files=()

    mapfile -d '' files < <(
        find . -type f -name '*.sh' -not -path './.git/*' -print0
    )

    if ((${#files[@]} == 0)); then
        echo "No shell scripts found."
        return 0
    fi

    shellcheck "${files[@]}"
}

check_yaml() {
    local files=()

    mapfile -d '' files < <(
        find . -type f \( -name '*.yml' -o -name '*.yaml' \) \
            -not -path './.git/*' -print0
    )

    if ((${#files[@]} == 0)); then
        echo "No YAML files found."
        return 0
    fi

    yamllint -c .yamllint "${files[@]}"
}

check_dependabot() {
    check-jsonschema \
        --schemafile https://json.schemastore.org/dependabot-2.0.json \
        .github/dependabot.yml
}

check_compose() {
    local files=(
        compose/diun.yml
        compose/mobileraker.yml
        compose/octoeverywhere.yml
        compose/spoolman.yml
    )

    local file
    local failed=0

    for file in "${files[@]}"; do
        echo "Checking $file"

        if [[ ! -f "$file" ]]; then
            echo "Missing Compose file: $file"
            failed=1
            continue
        fi

        if docker compose -f "$file" config --quiet; then
            echo "PASS: $file"
        else
            echo "FAIL: $file"
            failed=1
        fi
    done

    return "$failed"
}

echo "Print-Hub-Kit local pre-push checks"
echo "Repository: $ROOT_DIR"

run_check "Dependencies" check_dependencies

if ((FAIL == 0)); then
    run_check "ShellCheck" check_shellcheck
    run_check "YAML lint" check_yaml
    run_check "Dependabot schema" check_dependabot
    run_check "Docker Compose" check_compose
else
    echo "Skipping checks because required tools are missing."
fi

echo
echo "========================================"
echo "RESULT: $PASS passed, $FAIL failed"
echo "========================================"

if ((FAIL > 0)); then
    exit 1
fi

echo "All local checks passed."
exit 0
