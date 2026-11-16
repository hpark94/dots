#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

# Every external command the script runs against libvirt, the network or the
# VM is stubbed, HOME and the image directory point into BATS_TEST_TMPDIR, so
# no domain is defined and nothing is downloaded.

setup() {
    export HOME="${BATS_TEST_TMPDIR}/home"
    mkdir -p "${HOME}/.ssh"
    printf 'ssh-ed25519 AAAATESTKEY test@desktop\n' >"${HOME}/.ssh/id_ed25519.pub"
    export DEV_VM_IMAGE_DIR="${BATS_TEST_TMPDIR}/images"
    mkdir -p "${DEV_VM_IMAGE_DIR}"
    SCRIPT="${BATS_TEST_DIRNAME}/../dev-vm"
    BASE="${DEV_VM_IMAGE_DIR}/ubuntu-26.04-server-cloudimg-amd64.img"

    STUB_BIN="${BATS_TEST_TMPDIR}/stub-bin"
    mkdir -p "${STUB_BIN}"
    export STUB_LOG="${BATS_TEST_TMPDIR}/log"
    export SEED_COPY="${BATS_TEST_TMPDIR}/seed"
    mkdir -p "${SEED_COPY}"
    : >"${STUB_LOG}"

    # The image the curl stub serves, and the checksum list that matches it.
    export IMAGE_BODY="fake image"
    IMAGE_SUM=$(printf '%s' "${IMAGE_BODY}" | sha256sum | cut -d' ' -f1)
    export IMAGE_SUM

    # Defines the domain only when asked to, so a failure can come before or
    # after that point.
    export DOMAIN_MARK="${BATS_TEST_TMPDIR}/domain-defined"
    stub virt-install 'printf "virt-install %s\n" "$*" >>"${STUB_LOG}"
[[ -z "${VI_DEFINES:-}" ]] || : >"${DOMAIN_MARK}"
exit "${VI_STATUS:-0}"'
    stub qemu-img 'printf "qemu-img %s\n" "$*" >>"${STUB_LOG}"; : >"${@: -2:1}"'
    stub sleep ':'
    stub systemctl 'exit 3'
    # Keeps the two seed files before the script's EXIT trap removes them.
    stub genisoimage 'printf "genisoimage %s\n" "$*" >>"${STUB_LOG}"
while [[ $# -gt 0 ]]; do
    case "$1" in
        -output) : >"$2"; shift 2 ;;
        *meta-data | *user-data) cp "$1" "${SEED_COPY}/"; shift ;;
        *) shift ;;
    esac
done'
    stub curl 'printf "curl %s\n" "$*" >>"${STUB_LOG}"
if [[ "$*" == *SHA256SUMS* ]]; then
    printf "%s *ubuntu-26.04-server-cloudimg-amd64.img\n" "${CURL_SUM:-${IMAGE_SUM}}"
else
    printf "%s" "${IMAGE_BODY}" >"${@: -1}"
fi'
    stub virsh 'case "$3" in
    uri) printf "qemu:///system\n" ;;
    dominfo) [[ -n "${DOMAIN_EXISTS:-}" || -e "${DOMAIN_MARK}" ]] ;;
    domifaddr) printf " Name MAC address Protocol Address\n---\n vnet0 52:54:00:aa:bb:cc ipv4 192.168.122.50/24\n" ;;
esac'
    stub ssh 'printf "ssh %s\n" "$*" >>"${STUB_LOG}"; exit "${SSH_STATUS:-0}"'

    PATH="${STUB_BIN}:${PATH}"
}

stub() {
    printf '#!/usr/bin/env bash\n%s\n' "$2" >"${STUB_BIN}/$1"
    chmod +x "${STUB_BIN}/$1"
}

@test "dev-vm refuses more than one argument" {
    run "${SCRIPT}" one two
    [ "${status}" -ne 0 ]
    [[ "${output}" == "dev-vm: usage: dev-vm [name]" ]]
}

@test "dev-vm refuses a name that is no hostname" {
    run "${SCRIPT}" Dev_VM
    [ "${status}" -ne 0 ]
    [[ "${output}" == "dev-vm: invalid name 'Dev_VM'"* ]]
}

@test "dev-vm names a missing command" {
    # A PATH holding the stubs and the base tools only, without virt-install.
    rm "${STUB_BIN}/virt-install"
    local sys_bin="${BATS_TEST_TMPDIR}/sys-bin"
    mkdir -p "${sys_bin}"
    local tool
    for tool in bash env sha256sum; do
        ln -s "$(command -v "${tool}")" "${sys_bin}/${tool}"
    done
    PATH="${STUB_BIN}:${sys_bin}" run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == "dev-vm: virt-install not found on PATH" ]]
}

@test "dev-vm says why libvirt is unreachable" {
    stub virsh 'exit 1'
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"cannot reach qemu:///system without sudo"* ]]
}

@test "dev-vm refuses a missing image directory and says how to create it" {
    rmdir "${DEV_VM_IMAGE_DIR}"
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"missing or not writable"*"sudo install -d"* ]]
}

@test "dev-vm refuses an existing domain and creates nothing" {
    export DOMAIN_EXISTS=1
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == "dev-vm: domain dev already exists" ]]
    [ ! -s "${STUB_LOG}" ]
    [ -z "$(ls -A "${DEV_VM_IMAGE_DIR}")" ]
}

@test "dev-vm never overwrites a leftover disk" {
    printf 'keep\n' >"${DEV_VM_IMAGE_DIR}/dev.qcow2"
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"dev.qcow2 already exists" ]]
    [ "$(cat "${DEV_VM_IMAGE_DIR}/dev.qcow2")" == "keep" ]
}

@test "dev-vm drops a download whose checksum does not match" {
    export CURL_SUM=0000
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"checksum mismatch"* ]]
    [ ! -e "${BASE}" ]
    [ ! -e "${BASE}.part" ]
    ! grep -q '^virt-install' "${STUB_LOG}"
}

@test "dev-vm builds the VM and prints the ssh command" {
    run "${SCRIPT}"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"dev is ready: ssh hpark@192.168.122.50" ]]
    [ "$(cat "${BASE}")" == "${IMAGE_BODY}" ]
    grep -q "^qemu-img create -q -f qcow2 -F qcow2 -b ${BASE} ${DEV_VM_IMAGE_DIR}/dev.qcow2 60G$" "${STUB_LOG}"
    grep -q '^genisoimage .*-volid cidata -joliet -rock' "${STUB_LOG}"
    grep -q '^ssh .*hpark@192.168.122.50 cloud-init status --wait$' "${STUB_LOG}"
}

@test "dev-vm starts the domain as agreed" {
    run "${SCRIPT}" box
    [ "${status}" -eq 0 ]
    local line
    line=$(grep '^virt-install' "${STUB_LOG}")
    [[ "${line}" == *"--name box "* ]]
    [[ "${line}" == *"--memory 8192 "* ]]
    [[ "${line}" == *"--vcpus 4 "* ]]
    [[ "${line}" == *"--cpu host-passthrough "* ]]
    [[ "${line}" == *"--network network=default,model=virtio "* ]]
    [[ "${line}" == *"--disk path=${DEV_VM_IMAGE_DIR}/box-seed.iso,device=cdrom,readonly=on "* ]]
    # cloud-init 26.x ignores the seed virt-install builds itself.
    [[ "${line}" != *"--cloud-init"* ]]
    [[ "${line}" != *"--autostart"* ]]
}

@test "dev-vm writes the agreed seed" {
    run "${SCRIPT}" box
    [ "${status}" -eq 0 ]
    [ "$(cat "${SEED_COPY}/meta-data")" == "$(printf 'instance-id: "box"\nlocal-hostname: "box"')" ]
    local ud="${SEED_COPY}/user-data"
    [ "$(head -1 "${ud}")" == "#cloud-config" ]
    grep -qx 'hostname: "box"' "${ud}"
    grep -qx 'timezone: Europe/Berlin' "${ud}"
    grep -qx '  - name: hpark' "${ud}"
    grep -qx '    shell: /bin/bash' "${ud}"
    grep -qx '    sudo: ALL=(ALL) NOPASSWD:ALL' "${ud}"
    grep -qx '      - ssh-ed25519 AAAATESTKEY test@desktop' "${ud}"
    grep -qx 'ssh_pwauth: false' "${ud}"
    grep -qx '  - stow' "${ud}"
    grep -q 'apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin' "${ud}"
    grep -qx '  - usermod -aG docker hpark' "${ud}"
    # A colon in an unquoted runcmd line would turn it into a mapping.
    python3 -c '
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
assert all(isinstance(c, str) for c in d["runcmd"]), d["runcmd"]
assert d["runcmd"][0] == "set -e", d["runcmd"][0]
w = d["write_files"][0]
assert w["path"] == "/etc/apt/sources.list.d/docker.sources" and w["defer"] is True
assert "Suites: resolute\n" in w["content"]
' "${ud}"
}

@test "dev-vm reuses a base image already on disk" {
    printf '%s' "${IMAGE_BODY}" >"${BASE}"
    run "${SCRIPT}"
    [ "${status}" -eq 0 ]
    ! grep -q '^curl' "${STUB_LOG}"
}

@test "dev-vm reports a failed cloud-init" {
    export SSH_STATUS=1
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"cloud-init on dev finished with status 1"* ]]
}

@test "dev-vm gives up on a cloud-init that never finishes" {
    stub timeout 'exit 124'
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"cloud-init on dev not finished after 600s" ]]
}

@test "dev-vm keeps a name YAML would read as a boolean a string" {
    run "${SCRIPT}" true
    [ "${status}" -eq 0 ]
    python3 -c '
import sys, yaml
assert yaml.safe_load(open(sys.argv[1]))["hostname"] == "true"
m = yaml.safe_load(open(sys.argv[2]))
assert m["instance-id"] == "true" and m["local-hostname"] == "true", m
' "${SEED_COPY}/user-data" "${SEED_COPY}/meta-data"
}

@test "dev-vm refuses a missing ssh key before it touches anything" {
    rm "${HOME}/.ssh/id_ed25519.pub"
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == "dev-vm: ${HOME}/.ssh/id_ed25519.pub not found" ]]
    [ ! -s "${STUB_LOG}" ]
    [ -z "$(ls -A "${DEV_VM_IMAGE_DIR}")" ]
}

@test "dev-vm removes what it created when virt-install fails before a domain exists" {
    export VI_STATUS=1
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [ ! -e "${DEV_VM_IMAGE_DIR}/dev.qcow2" ]
    [ ! -e "${DEV_VM_IMAGE_DIR}/dev-seed.iso" ]
    [[ "${output}" == *"dev-vm: removed ${DEV_VM_IMAGE_DIR}/dev.qcow2"* ]]
    [ "$(cat "${BASE}")" == "${IMAGE_BODY}" ]
}

@test "dev-vm keeps the files of a domain virt-install defined before failing" {
    export VI_STATUS=1 VI_DEFINES=1
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [ -e "${DEV_VM_IMAGE_DIR}/dev.qcow2" ]
    [ -e "${DEV_VM_IMAGE_DIR}/dev-seed.iso" ]
    [[ "${output}" != *"removed"* ]]
}

@test "dev-vm keeps the files when the wait after virt-install fails" {
    export SSH_STATUS=1
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [ -e "${DEV_VM_IMAGE_DIR}/dev.qcow2" ]
    [ -e "${DEV_VM_IMAGE_DIR}/dev-seed.iso" ]
}

@test "dev-vm leaves a leftover seed alone when it refuses to start" {
    printf 'keep\n' >"${DEV_VM_IMAGE_DIR}/dev-seed.iso"
    run "${SCRIPT}"
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"dev-seed.iso already exists" ]]
    [ "$(cat "${DEV_VM_IMAGE_DIR}/dev-seed.iso")" == "keep" ]
}
