#!/usr/bin/env bash
# Run a command in the Verilator image with the repo mounted at /work.
# Usage: tools/vsim.sh make -C sim/opl4 test
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
image="${VSIM_IMAGE:-tsconf-vsim:bullseye}"
dockerfile="$root/tools/vsim.Dockerfile"
want="$(sha256sum "$dockerfile" | cut -d' ' -f1)"
have="$(docker image inspect -f '{{ index .Config.Labels "dockerfile.sha" }}' "$image" 2>/dev/null || true)"
if [ "$have" != "$want" ]; then
    docker build --label "dockerfile.sha=$want" -t "$image" - < "$dockerfile" >&2
fi
exec docker run --rm -v "$root":/work -w /work -u "$(id -u):$(id -g)" -e HOME=/tmp \
    -e DDR_LAT -e DDR_TRACE -e CLK_HZ "$image" "$@"
