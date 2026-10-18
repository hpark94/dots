#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

# flatpak is stubbed to record its arguments, so no Xournal++ window opens.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../xournalpp"
    STUB_BIN="${BATS_TEST_TMPDIR}/stub-bin"
    mkdir -p "${STUB_BIN}"
    cat >"${STUB_BIN}/flatpak" <<'STUB_EOF'
#!/usr/bin/env bash
printf '%s\n' "$@"
STUB_EOF
    chmod +x "${STUB_BIN}/flatpak"
}

@test "xournalpp runs the flatpak with every argument intact" {
    PATH="${STUB_BIN}:${PATH}" run "${SCRIPT}" "a file.pdf" --page=2
    [ "${status}" -eq 0 ]
    [ "${output}" = "$(printf '%s\n' run com.github.xournalpp.xournalpp "a file.pdf" --page=2)" ]
}

@test "xournalpp fails when flatpak is missing" {
    PATH="${BATS_TEST_TMPDIR}/empty" run "${BASH}" "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"flatpak not available"* ]]
}
