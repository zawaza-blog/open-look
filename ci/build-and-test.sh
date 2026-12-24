#!/usr/bin/env bash
# Full build and every project test; runs inside a container from ci/run.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
build="$PWD/build/docker"
logs="$PWD/build/ci-logs"
export LC_ALL=C.UTF-8
export MOSAIX_DISABLE_SANDBOX=1
ulimit -n 1024
ulimit -c 0

cmake -S . -B "$build" -DCMAKE_BUILD_TYPE=Debug -DOPENLOOK_STAGE_DIR="$PWD/bin"
cmake --build "$build" --parallel "$(nproc)"
units=(clock_preferences clock_face panel_fit textsw_close terminal_model)
cmake --build "$build" --parallel "$(nproc)" --target "${units[@]/%/_test}" \
    props_color_test regional_props_test utf8_panel_test button_alignment_test

failed=()
check() {
    local name=$1 start=$SECONDS status=0
    shift
    timeout -k 5 180 "$@" > "$logs/$name.log" 2>&1 || status=$?
    printf '%-22s %-6s %3ss\n' "$name" "$( ((status)) && echo "FAIL" || echo pass)" $((SECONDS - start))
    if ((status)); then
        failed+=("$name")
        tail -n 25 "$logs/$name.log"
    fi
}
unit() {
    export OPENWINHOME="$build/runtime" OPENLOOK_CONFIG_DIR="$build/runtime/etc/openlook"
    export LD_LIBRARY_PATH="$build/runtime/lib" XV_USE_XGETVISUALINFO_ALL=1 DISPLAY=:97
    local fonts="$OPENWINHOME/share/fonts/openlook/bdf" status=0
    Xvfb :97 -noreset -screen 0 1280x900x24 \
        -fp "$fonts/misc,$fonts/75dpi,$fonts/100dpi,built-ins" &
    local server=$!
    for ((i=0; i<100; ++i)); do
        xdpyinfo >/dev/null 2>&1 && break
        sleep 0.1
    done
    xrdb -merge config/Xdefaults
    "$build/tests/$1_test" || status=$?
    kill "$server"
    wait "$server" || true
    return "$status"
}
export build
export -f unit

check install-tree python3 tests/check-install-tree.py bin
for name in "${units[@]}"; do check "$name" bash -c "unit $name"; done
for name in button-alignment props-colors regional restart session-restore terminal utf8; do
    check "$name" python3 "tests/run-$name.py" --build "$build"
done
for name in calculator filemgr resize virtual-desktop; do
    check "$name" bash "tests/run-$name-smoke.sh" --inside
done
if [[ -x "$build/runtime/bin/mosaix" ]]; then
    check mosaix bash tests/run-mosaix-smoke.sh --inside
fi
if ((${#failed[@]})); then
    echo "Failed: ${failed[*]}" >&2
    exit 1
fi
echo 'All tests passed.'
