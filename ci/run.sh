#!/usr/bin/env bash
# Build and test in a clean container: ci/run.sh debian|opensuse|redhat
# The container uses the processor type of this machine (x86-64 or arm64).
set -euo pipefail
cd "$(dirname "$0")/.."
distro="${1:?usage: ci/run.sh debian|opensuse|redhat}"
image="openlook-ci:$distro"
# The CMake cache is distribution specific; downloads can be shared.
if [[ -f build/docker/ci-distro && "$(cat build/docker/ci-distro)" != "$distro" ]]; then
    echo "build/docker belongs to $(cat build/docker/ci-distro); remove it first." >&2
    exit 1
fi
docker build --tag "$image" --build-arg "CI_UID=$(id -u)" - < "ci/Dockerfile.$distro"
mkdir -p build/docker build/ci-logs build/installed-smoke
echo "$distro" > build/docker/ci-distro
# gdb drives the File Manager test and needs ptrace.
docker run --rm --init --cap-add SYS_PTRACE --user "$(id -u)" --env HOME=/tmp \
    --mount "type=bind,src=$PWD,dst=$PWD" --workdir "$PWD" "$image" bash ci/build-and-test.sh
# The installation is unpacked over the root of a second, offline container.
docker run --rm --init --network none \
    --mount "type=bind,src=$PWD/bin,dst=/package,readonly" \
    --mount "type=bind,src=$PWD/tests,dst=/tests,readonly" \
    --mount "type=bind,src=$PWD/build/installed-smoke,dst=/logs" \
    "$image" bash /tests/run-installed-smoke.sh --inside
