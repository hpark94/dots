#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

# The script is run with PATH set to the stub directory alone, never with the
# stubs merely prepended: protonvpn and nmcli exist on the developing machine
# and would act on the real connection. bash and grep are symlinked in because
# the script and the stub shebangs need them.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../protonvpn-connect"

    STUB_BIN="${BATS_TEST_TMPDIR}/stub-bin"
    mkdir -p "${STUB_BIN}"

    PROTONVPN_LOG="${BATS_TEST_TMPDIR}/protonvpn.log"
    NMCLI_LOG="${BATS_TEST_TMPDIR}/nmcli.log"
    : >"${NMCLI_LOG}"

    ln -s "$(command -v bash)" "${STUB_BIN}/bash"
    ln -s "$(command -v grep)" "${STUB_BIN}/grep"

    make_protonvpn_stub 0
    make_nmcli_stub "proton0
pvpnksintrf0
enp1s0" tunnel-uuid killswitch-uuid
}

# $1 = the exit status of protonvpn connect. One argument per line, so an
# argument containing a space is distinguishable from two arguments.
make_protonvpn_stub() {
    cat >"${STUB_BIN}/protonvpn" <<STUB_EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" >"${PROTONVPN_LOG}"
exit $1
STUB_EOF
    chmod +x "${STUB_BIN}/protonvpn"
}

# $1 = the devices NetworkManager lists, $2 = the connection on proton0, $3 =
# the connection on pvpnksintrf0.
make_nmcli_stub() {
    cat >"${STUB_BIN}/nmcli" <<STUB_EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${NMCLI_LOG}"
case "\$*" in
"-g DEVICE device status") printf '%s\n' "$1" ;;
"-g GENERAL.CON-UUID device show proton0") printf '%s\n' "$2" ;;
"-g GENERAL.CON-UUID device show pvpnksintrf0") printf '%s\n' "$3" ;;
"connection modify "*) ;;
*) exit 10 ;;
esac
STUB_EOF
    chmod +x "${STUB_BIN}/nmcli"
}

run_connect() {
    run --separate-stderr env PATH="${STUB_BIN}" /usr/bin/bash "${SCRIPT}" "$@"
}

@test "connects, then turns off autoconnect on the tunnel and the kill switch" {
    run_connect --p2p
    [ "${status}" -eq 0 ]
    [ "$(cat "${PROTONVPN_LOG}")" = "connect
--p2p" ]
    [ "$(grep '^connection modify' "${NMCLI_LOG}")" = "connection modify --temporary tunnel-uuid connection.autoconnect no
connection modify --temporary killswitch-uuid connection.autoconnect no" ]
}

@test "without a kill switch only the tunnel is changed" {
    make_nmcli_stub "proton0
enp1s0" tunnel-uuid ""

    run_connect --p2p
    [ "${status}" -eq 0 ]
    [ "$(grep '^connection modify' "${NMCLI_LOG}")" = "connection modify --temporary tunnel-uuid connection.autoconnect no" ]
}

@test "arguments reach protonvpn connect unchanged, including one containing a space" {
    run_connect --country DE 'two words'
    [ "${status}" -eq 0 ]
    [ "$(cat "${PROTONVPN_LOG}")" = "connect
--country
DE
two words" ]
}

@test "a failed connect changes no profile and passes its status on" {
    make_protonvpn_stub 3

    run_connect --p2p
    [ "${status}" -eq 3 ]
    [ ! -s "${NMCLI_LOG}" ]
}

@test "a tunnel device without a connection fails loudly" {
    make_nmcli_stub "proton0" "" ""

    run_connect --p2p
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *"no connection on proton0"* ]]
}

@test "a missing tunnel device fails" {
    cat >"${STUB_BIN}/nmcli" <<STUB_EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${NMCLI_LOG}"
case "\$*" in
"-g DEVICE device status") printf 'enp1s0\n' ;;
*) exit 10 ;;
esac
STUB_EOF

    run_connect --p2p
    [ "${status}" -ne 0 ]
    [ -z "$(grep '^connection modify' "${NMCLI_LOG}")" ]
}

@test "no protonvpn refuses before anything runs" {
    rm "${STUB_BIN}/protonvpn"

    run_connect --p2p
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *"command not found: protonvpn"* ]]
    [ ! -s "${NMCLI_LOG}" ]
}

@test "no nmcli refuses before protonvpn connects" {
    rm "${STUB_BIN}/nmcli"

    run_connect --p2p
    [ "${status}" -eq 1 ]
    [[ "${stderr}" == *"command not found: nmcli"* ]]
    [ ! -f "${PROTONVPN_LOG}" ]
}
