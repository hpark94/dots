#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

# XDG_RUNTIME_DIR points into BATS_TEST_TMPDIR, and monitor-sensor and swaymsg
# are stubs, so neither the real sensor nor the live display is touched. The
# stub sensor prints what the test put in SENSOR_OUT, then stays alive the way
# the real one does. Every run closes bats' fd 3, which the watcher would
# otherwise inherit and hold open.

setup() {
    export XDG_RUNTIME_DIR="${BATS_TEST_TMPDIR}/run"
    mkdir -p "${XDG_RUNTIME_DIR}"
    PID_FILE="${XDG_RUNTIME_DIR}/auto-rotate.pid"
    SCRIPT="${BATS_TEST_DIRNAME}/../auto-rotate"

    STUB_BIN="${BATS_TEST_TMPDIR}/stub-bin"
    mkdir -p "${STUB_BIN}"
    PATH="${STUB_BIN}:${PATH}"
    SENSOR_OUT="${BATS_TEST_TMPDIR}/sensor-out"
    SWAYMSG_LOG="${BATS_TEST_TMPDIR}/swaymsg.log"
    SENSOR_PID="${BATS_TEST_TMPDIR}/sensor.pid"
    : >"${SENSOR_OUT}"

    cat >"${STUB_BIN}/monitor-sensor" <<STUB_EOF
#!/usr/bin/env bash
printf '%s\n' "\$\$" >"${SENSOR_PID}"
cat "${SENSOR_OUT}"
exec sleep 30
STUB_EOF
    cat >"${STUB_BIN}/swaymsg" <<STUB_EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${SWAYMSG_LOG}"
STUB_EOF
    chmod +x "${STUB_BIN}/monitor-sensor" "${STUB_BIN}/swaymsg"
}

# Only ever kills the process group this suite started itself.
teardown() {
    if [[ -r "${PID_FILE}" ]]; then
        kill -- "-$(cat "${PID_FILE}")" 2>/dev/null || true
    fi
}

# $1 = expected number of swaymsg calls; gives up after five seconds.
wait_for_calls() {
    local i
    for ((i = 0; i < 50; i++)); do
        [[ "$(wc -l <"${SWAYMSG_LOG}" 2>/dev/null || echo 0)" -ge "$1" ]] && return 0
        sleep 0.1
    done
    return 1
}

@test "each orientation turns eDP-1 to its transform" {
    cat >"${SENSOR_OUT}" <<'EOF'
    Accelerometer orientation changed: right-up
    Accelerometer orientation changed: bottom-up
    Accelerometer orientation changed: left-up
    Accelerometer orientation changed: normal
EOF
    run "${SCRIPT}" start 3>&-
    [ "${status}" -eq 0 ]
    wait_for_calls 4
    [ "$(cat "${SWAYMSG_LOG}")" = "output eDP-1 transform 90
output eDP-1 transform 180
output eDP-1 transform 270
output eDP-1 transform normal" ]
}

@test "lines that report no orientation change are ignored" {
    cat >"${SENSOR_OUT}" <<'EOF'
=== Has accelerometer (orientation: undefined, tilt: undefined)
=== No ambient light sensor
    Tilt changed: tilted-down
    Accelerometer orientation changed: undefined
    Accelerometer orientation changed: left-up
EOF
    run "${SCRIPT}" start 3>&-
    [ "${status}" -eq 0 ]
    wait_for_calls 1
    sleep 0.3
    [ "$(cat "${SWAYMSG_LOG}")" = "output eDP-1 transform 270" ]
}

@test "an orientation the sensor already knows at start is applied" {
    printf '=== Has accelerometer (orientation: right-up, tilt: vertical)\n' >"${SENSOR_OUT}"
    run "${SCRIPT}" start 3>&-
    [ "${status}" -eq 0 ]
    wait_for_calls 1
    [ "$(cat "${SWAYMSG_LOG}")" = "output eDP-1 transform 90" ]
}

@test "a failing swaymsg ends the watcher and its sensor, so a later start works" {
    mv "${STUB_BIN}/swaymsg" "${STUB_BIN}/swaymsg.ok"
    printf '#!/usr/bin/env bash\nexit 1\n' >"${STUB_BIN}/swaymsg"
    chmod +x "${STUB_BIN}/swaymsg"
    printf '    Accelerometer orientation changed: left-up\n' >"${SENSOR_OUT}"
    run "${SCRIPT}" start 3>&-
    sleep 0.3
    run ! kill -0 "$(cat "${SENSOR_PID}")"

    mv "${STUB_BIN}/swaymsg.ok" "${STUB_BIN}/swaymsg"
    run "${SCRIPT}" start 3>&-
    [ "${status}" -eq 0 ]
    wait_for_calls 1
}

@test "a sensor that exits at once is reported instead of claimed as success" {
    printf '#!/usr/bin/env bash\nexit 1\n' >"${STUB_BIN}/monitor-sensor"
    run --separate-stderr "${SCRIPT}" start 3>&-
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *"auto-rotate: the watcher exited immediately"* ]]
    [ ! -e "${PID_FILE}" ]
}

@test "start leaves a running watcher alone" {
    run "${SCRIPT}" start 3>&-
    local pid
    pid=$(cat "${PID_FILE}")

    run "${SCRIPT}" start 3>&-
    [ "${status}" -eq 0 ]
    [ "$(cat "${PID_FILE}")" = "${pid}" ]
    kill -0 "${pid}"
}

@test "toggle stops the watcher and its sensor, and leaves the display as it is" {
    run "${SCRIPT}" start 3>&-
    local pid
    pid=$(cat "${PID_FILE}")
    sleep 0.3

    run "${SCRIPT}" toggle 3>&-
    [ "${status}" -eq 0 ]
    [ ! -e "${PID_FILE}" ]
    sleep 0.3
    [ -z "$(pgrep -g "${pid}")" ]
    [ ! -e "${SWAYMSG_LOG}" ]
}

@test "toggle starts the watcher when none runs" {
    run "${SCRIPT}" toggle 3>&-
    [ "${status}" -eq 0 ]
    kill -0 "$(cat "${PID_FILE}")"
}

@test "a PID recycled by an unrelated process is left alone" {
    sleep 30 >/dev/null 2>&1 3>&- &
    local helper=$!
    printf '%s\n' "${helper}" >"${PID_FILE}"

    run "${SCRIPT}" toggle 3>&-
    [ "${status}" -eq 0 ]
    kill -0 "${helper}"
    [ "$(cat "${PID_FILE}")" != "${helper}" ]
    kill "${helper}"
}

@test "a missing monitor-sensor is refused" {
    rm "${STUB_BIN}/monitor-sensor"
    ln -s "$(command -v bash)" "${STUB_BIN}/bash"
    run --separate-stderr env PATH="${STUB_BIN}" bash "${SCRIPT}" start
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *"auto-rotate: monitor-sensor not available."* ]]
}

@test "an unknown argument is refused" {
    run --separate-stderr "${SCRIPT}" rotate
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *"usage: auto-rotate start|toggle"* ]]
}
