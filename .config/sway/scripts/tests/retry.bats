#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

# The script is run with PATH set to the stub directory alone, so a real
# notify-send on the developing machine never fires and its absence can be
# tested. sleep is a stub, so the twenty second pauses cost the suite nothing.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../retry"

    STUB_BIN="${BATS_TEST_TMPDIR}/stub-bin"
    mkdir -p "${STUB_BIN}"

    RUN_LOG="${BATS_TEST_TMPDIR}/runs.log"
    SLEEP_LOG="${BATS_TEST_TMPDIR}/sleep.log"
    NOTIFY_LOG="${BATS_TEST_TMPDIR}/notify.log"
    ARGS="${BATS_TEST_TMPDIR}/args"
    : >"${RUN_LOG}"
    : >"${SLEEP_LOG}"
    : >"${NOTIFY_LOG}"

    ln -s "$(command -v bash)" "${STUB_BIN}/bash"

    cat >"${STUB_BIN}/sleep" <<STUB_EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${SLEEP_LOG}"
STUB_EOF

    cat >"${STUB_BIN}/notify-send" <<STUB_EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${NOTIFY_LOG}"
STUB_EOF

    chmod +x "${STUB_BIN}"/sleep "${STUB_BIN}"/notify-send

    make_app_stub 0
}

# $1 = how many runs fail with exit 3 before one succeeds.
make_app_stub() {
    cat >"${STUB_BIN}/fake-app" <<STUB_EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" >"${ARGS}"
printf 'run\n' >>"${RUN_LOG}"
mapfile -t runs <"${RUN_LOG}"
if ((\${#runs[@]} > $1)); then
    exit 0
fi
exit 3
STUB_EOF
    chmod +x "${STUB_BIN}/fake-app"
}

run_retry() {
    run --separate-stderr env PATH="${STUB_BIN}" /usr/bin/bash "${SCRIPT}" "$@"
}

count() {
    mapfile -t lines <"$1"
    printf '%s\n' "${#lines[@]}"
}

naps_are_twenty_seconds() {
    mapfile -t lines <"${SLEEP_LOG}"
    local line
    for line in "${lines[@]}"; do
        [ "${line}" = "20" ] || return 1
    done
}

@test "a command that succeeds at once runs once and never waits" {
    run_retry fake-app
    [ "${status}" -eq 0 ]
    [ "$(count "${RUN_LOG}")" -eq 1 ]
    [ "$(count "${SLEEP_LOG}")" -eq 0 ]
    [ "$(count "${NOTIFY_LOG}")" -eq 0 ]
}

@test "a command that fails twice succeeds on the third attempt, silently" {
    make_app_stub 2

    run_retry fake-app
    [ "${status}" -eq 0 ]
    [ "$(count "${RUN_LOG}")" -eq 3 ]
    [ "$(count "${SLEEP_LOG}")" -eq 2 ]
    naps_are_twenty_seconds
    [ "$(count "${NOTIFY_LOG}")" -eq 0 ]
    [[ "${stderr}" == *"attempt 1 of 3"* ]]
    [[ "${stderr}" == *"attempt 2 of 3"* ]]
}

@test "a command that always fails gives up after three attempts and notifies" {
    make_app_stub 999

    run_retry fake-app
    [ "${status}" -eq 3 ]
    [ "$(count "${RUN_LOG}")" -eq 3 ]
    [ "$(count "${SLEEP_LOG}")" -eq 2 ]
    naps_are_twenty_seconds
    [ "$(count "${NOTIFY_LOG}")" -eq 1 ]
    [[ "$(cat "${NOTIFY_LOG}")" == *"fake-app failed"* ]]
    [[ "${stderr}" == *"fake-app failed 3 times, giving up."* ]]
}

@test "without notify-send, giving up is reported on stderr alone" {
    make_app_stub 999
    rm "${STUB_BIN}/notify-send"

    run_retry fake-app
    [ "${status}" -eq 3 ]
    [ "$(count "${RUN_LOG}")" -eq 3 ]
    [[ "${stderr}" == *"fake-app failed 3 times, giving up."* ]]
}

@test "arguments reach the command unchanged, including one containing a space" {
    run_retry fake-app connect --p2p 'two words'
    [ "${status}" -eq 0 ]
    [ "$(cat "${ARGS}")" = "connect
--p2p
two words" ]
}

@test "no command at all is a usage error" {
    run_retry
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *"usage: retry <command> [args...]"* ]]
}

@test "a command that is not on PATH fails before any attempt" {
    run_retry no-such-command
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *"command not found: no-such-command"* ]]
    [ "$(count "${SLEEP_LOG}")" -eq 0 ]
}
