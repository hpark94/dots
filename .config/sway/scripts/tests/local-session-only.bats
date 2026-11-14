#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

# The script is run with PATH set to the stub directory alone, never with the
# stubs merely prepended: loginctl exists on the developing machine and would
# answer about the real session. bash is symlinked in because the script and the
# stub shebangs need it.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../local-session-only"

    STUB_BIN="${BATS_TEST_TMPDIR}/stub-bin"
    mkdir -p "${STUB_BIN}"

    LOGINCTL_LOG="${BATS_TEST_TMPDIR}/loginctl.log"
    RAN="${BATS_TEST_TMPDIR}/ran"
    : >"${LOGINCTL_LOG}"

    ln -s "$(command -v bash)" "${STUB_BIN}/bash"

    # One argument per line, so an argument containing a space is
    # distinguishable from two arguments.
    cat >"${STUB_BIN}/fake-app" <<STUB_EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" >"${RAN}"
STUB_EOF
    chmod +x "${STUB_BIN}/fake-app"

    make_loginctl_stub 2 seat0
}

# $1 = the display session logind reports, $2 = that session's seat.
make_loginctl_stub() {
    cat >"${STUB_BIN}/loginctl" <<STUB_EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${LOGINCTL_LOG}"
case "\$1" in
show-user) printf '%s\n' "$1" ;;
show-session) printf '%s\n' "$2" ;;
esac
STUB_EOF
    chmod +x "${STUB_BIN}/loginctl"
}

run_gated() {
    run --separate-stderr env PATH="${STUB_BIN}" USER=tester /usr/bin/bash "${SCRIPT}" "$@"
}

@test "a session at a seat runs the command" {
    run_gated fake-app
    [ "${status}" -eq 0 ]
    [ -f "${RAN}" ]
    [ "$(cat "${LOGINCTL_LOG}")" = "show-user tester -p Display --value
show-session 2 -p Seat --value" ]
}

@test "a session without a seat skips the command and says why" {
    make_loginctl_stub 7 ""

    run_gated fake-app
    [ "${status}" -eq 0 ]
    [ ! -f "${RAN}" ]
    [[ "${stderr}" == *"session 7 has no seat"* ]]
    [[ "${stderr}" == *"not starting fake-app"* ]]
}

@test "no display session refuses the command loudly" {
    make_loginctl_stub "" seat0

    run_gated fake-app
    [ "${status}" -eq 1 ]
    [ ! -f "${RAN}" ]
    [[ "${stderr}" == *"tester has no display session"* ]]
}

@test "a loginctl that fails refuses the command" {
    cat >"${STUB_BIN}/loginctl" <<STUB_EOF
#!/usr/bin/env bash
exit 1
STUB_EOF
    chmod +x "${STUB_BIN}/loginctl"

    run_gated fake-app
    [ "${status}" -ne 0 ]
    [ ! -f "${RAN}" ]
}

@test "no loginctl refuses the command" {
    rm "${STUB_BIN}/loginctl"

    run_gated fake-app
    [ "${status}" -eq 1 ]
    [ ! -f "${RAN}" ]
    [[ "${stderr}" == *"loginctl not available"* ]]
}

@test "arguments reach the command unchanged, including one containing a space" {
    run_gated fake-app connect --p2p 'two words'
    [ "${status}" -eq 0 ]
    [ "$(cat "${RAN}")" = "connect
--p2p
two words" ]
}

@test "no command at all is a usage error" {
    run_gated
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *"usage: local-session-only <command> [args...]"* ]]
}

@test "a command that is not on PATH fails before logind is asked" {
    run_gated no-such-command
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *"command not found: no-such-command"* ]]
    [ ! -s "${LOGINCTL_LOG}" ]
}
