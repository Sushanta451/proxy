#!/usr/bin/env bash
# --delay 300 must make a round trip take at least 300 ms: one applied delay
# per direction it covers. --direction c>u delays only the request leg, so a
# round trip clears the delay once; --direction both delays both legs, so the
# round trip clears it twice.
#
# This only checks the lower bound. delay_test.sh checks the upper bound too,
# confirming a direction that is not selected stays undelayed.
set -euo pipefail

bin_dir="${1:?binary directory}"
tap_port="${2:?proxy port}"
echo_port="${3:?upstream port}"

# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"

delay_ms=300
message="round-trip-me"

# Round-trips $message through the proxy with --delay $delay_ms and
# --direction set to $1, and prints the elapsed ms tcptap-send reported.
elapsed_for() {
  start echo "${bin_dir}/tcptap-echo" "${echo_port}"
  echo_pid="${last_pid}"
  wait_for_line "${work}/echo.log" "echo listening" || fail "upstream never came up"

  start tap "${bin_dir}/tcptap" --listen "${tap_port}" --upstream "127.0.0.1:${echo_port}" \
    --once --delay "${delay_ms}" --direction "$1"
  tap_pid="${last_pid}"
  wait_for_line "${work}/tap.log" "listening on" || fail "proxy never came up for --direction $1"

  "${bin_dir}/tcptap-send" "${tap_port}" "${message}" >"${work}/send.log" 2>&1 \
    || fail "client exited non-zero for --direction $1"
  wait "${tap_pid}" || fail "proxy exited non-zero for --direction $1"
  wait "${echo_pid}" || fail "upstream exited non-zero for --direction $1"

  grep -q "got [0-9]\{1,\} bytes \[${message}\]" "${work}/send.log" \
    || fail "--direction $1 reply bytes did not match what was sent"

  sed -n 's/^elapsed \([0-9]\{1,\}\) ms$/\1/p' "${work}/send.log"
}

elapsed="$(elapsed_for "c>u")"
[ -n "${elapsed}" ] || fail "--direction c>u never reported an elapsed time"
[ "${elapsed}" -ge "${delay_ms}" ] \
  || fail "--direction c>u elapsed ${elapsed} ms, under ${delay_ms}: round trip skipped the delay"

elapsed="$(elapsed_for "both")"
[ -n "${elapsed}" ] || fail "--direction both never reported an elapsed time"
[ "${elapsed}" -ge "$((delay_ms * 2))" ] \
  || fail "--direction both elapsed ${elapsed} ms, under $((delay_ms * 2)): round trip only cleared the delay once"

echo "PASS: --delay ${delay_ms} held the round trip at least once per selected direction"
