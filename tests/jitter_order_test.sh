#!/usr/bin/env bash
# A large payload must still arrive whole and in order once --jitter spreads
# each chunk's delay around the mean instead of holding it fixed.
#
# The plain large-payload case alone would not catch a reordering bug:
# --jitter varies each held chunk's due time, and if that ever let a later
# chunk become due before an earlier one, the echoed bytes would come back
# shuffled. --seed pins the draw so a failure here reproduces exactly.
set -euo pipefail

bin_dir="${1:?binary directory}"
tap_port="${2:?proxy port}"
echo_port="${3:?upstream port}"

# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"

message="$(seq -w 1 2500 | tr -d '\n')"
size="${#message}"
[ "${size}" -eq 10000 ] || fail "built a ${size}-byte payload, wanted 10000"

start echo "${bin_dir}/tcptap-echo" "${echo_port}"
wait_for_line "${work}/echo.log" "echo listening" || fail "upstream never came up"
start tap "${bin_dir}/tcptap" --listen "${tap_port}" --upstream "127.0.0.1:${echo_port}" \
  --once --delay 20 --jitter 20 --seed 1
wait_for_line "${work}/tap.log" "listening on" || fail "proxy never came up"

"${bin_dir}/tcptap-send" "${tap_port}" "${message}" >"${work}/send.log" 2>&1 \
  || fail "client exited non-zero"
# last_pid, not pids[-1]: macOS's bash cannot index an array from the end.
wait "${last_pid}" || fail "proxy exited non-zero"

# Compared as strings, not with grep: macOS grep runs out of memory on a
# 10000-byte pattern.
reply="$(sed -n "s/^got ${size} bytes \[\(.*\)\]\$/\1/p" "${work}/send.log")"
[ "${reply}" = "${message}" ] || fail "the jittered payload did not come back byte for byte"

echo "PASS: ${size} jittered bytes arrived whole and in order"
