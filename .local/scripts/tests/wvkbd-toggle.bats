#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

# The script is run with PATH set to the stub directory alone, never with the
# stubs merely prepended: pkill exists on the developing machine, and a real
# call would toggle the running keyboard. bash is symlinked in because the
# script and the stub shebangs need it. The pkill stub fails the way pkill does
# when nothing matches if STATE_DIR/not-running exists.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../wvkbd-toggle"

    STUB_BIN="${BATS_TEST_TMPDIR}/stub-bin"
    mkdir -p "${STUB_BIN}"

    export STATE_DIR="${BATS_TEST_TMPDIR}/state"
    mkdir -p "${STATE_DIR}"

    ln -s "$(command -v bash)" "${STUB_BIN}/bash"

    # Every stub logs its arguments joined by '|', one call per line.
    cat >"${STUB_BIN}/pkill" <<'STUB_EOF'
#!/usr/bin/env bash
(IFS='|'; printf '%s\n' "$*") >>"${STATE_DIR}/pkill.log"
[[ ! -e "${STATE_DIR}/not-running" ]]
STUB_EOF

    cat >"${STUB_BIN}/notify-send" <<'STUB_EOF'
#!/usr/bin/env bash
(IFS='|'; printf '%s\n' "$*") >>"${STATE_DIR}/notify-send.log"
STUB_EOF

    chmod +x "${STUB_BIN}/pkill" "${STUB_BIN}/notify-send"
}

run_toggle() {
    run --separate-stderr env PATH="${STUB_BIN}" /usr/bin/bash "${SCRIPT}" "$@"
}

calls() {
    if [ -e "${STATE_DIR}/$1.log" ]; then
        printf '%s\n' "$(<"${STATE_DIR}/$1.log")"
    fi
}

# A refusal says why on stderr and in a notification, and exits non-zero.
assert_notified_refusal() {
    [ "${status}" -ne 0 ]
    [[ "${stderr}" == *"$1"* ]]
    [[ "$(calls notify-send)" == "On-screen keyboard failed|"*"$1"* ]]
}

@test "wvkbd-toggle signals the keyboard by its exact name and stays quiet" {
    run_toggle
    [ "${status}" -eq 0 ]
    [ "$(calls pkill)" = "-RTMIN|-x|wvkbd-mobintl" ]
    [ -z "$(calls notify-send)" ]
}

@test "wvkbd-toggle refuses with a notification when the keyboard is not running" {
    touch "${STATE_DIR}/not-running"
    run_toggle
    assert_notified_refusal "wvkbd-mobintl is not running"
}

@test "wvkbd-toggle refuses with a notification when pkill is missing" {
    rm "${STUB_BIN}/pkill"
    run_toggle
    assert_notified_refusal "command not found: pkill"
}

@test "wvkbd-toggle refuses an argument without signalling" {
    run_toggle show
    assert_notified_refusal "usage: wvkbd-toggle"
    [ -z "$(calls pkill)" ]
}

@test "wvkbd-toggle refuses on stderr alone when notify-send is missing" {
    rm "${STUB_BIN}/notify-send"
    run_toggle
    [ "${status}" -ne 0 ]
    [[ "${stderr}" == *"command not found: notify-send"* ]]
    [ -z "$(calls pkill)" ]
}
