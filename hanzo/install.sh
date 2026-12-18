#!/usr/bin/env bash
# Copyright Hanzo AI Inc.
# SPDX-License-Identifier: Apache-2.0
#
# Install Hanzo KVM runtime binary and hardened Cloud Hypervisor configs.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

PREFIX="${PREFIX:-/opt/hanzo-kvm}"
SYSCONFDIR="${SYSCONFDIR:-/etc/hanzo-kvm}"
CRI_BIN_DIR="${CRI_BIN_DIR:-/usr/local/bin}"
DESTDIR="${DESTDIR:-}"
BINARY_PATH="${BINARY_PATH:-}"
DRY_RUN=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [options]

Install the Hanzo KVM runtime and hardened Cloud Hypervisor configuration.

Options:
  --binary PATH      Path to built hanzo-kvm runtime binary
                     (default: auto-detect hanzo/dist/bin/hanzo-kvm)
  --prefix DIR       Install prefix (default: /opt/hanzo-kvm)
  --sysconfdir DIR   Node-local config override dir (default: /etc/hanzo-kvm)
  --cri-bin-dir DIR  Directory for containerd CRI discovery symlink
                     (default: /usr/local/bin)
  --destdir DIR      Staging root prepended to install paths (default: empty)
  --dry-run          Print actions without modifying the filesystem
  -h, --help         Show this help text
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --binary)
            BINARY_PATH="$2"
            shift 2
            ;;
        --prefix)
            PREFIX="$2"
            shift 2
            ;;
        --sysconfdir)
            SYSCONFDIR="$2"
            shift 2
            ;;
        --cri-bin-dir)
            CRI_BIN_DIR="$2"
            shift 2
            ;;
        --destdir)
            DESTDIR="$2"
            shift 2
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "error: unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

run() {
    if [[ "$DRY_RUN" -eq 1 ]]; then
        printf '[dry-run] %s\n' "$*"
    else
        "$@"
    fi
}

if [[ -z "$BINARY_PATH" ]]; then
    for candidate in \
        "${SCRIPT_DIR}/dist/bin/hanzo-kvm" \
        "${SCRIPT_DIR}/bin/hanzo-kvm" \
        "${SCRIPT_DIR}/../target/release/containerd-shim-kata-v2" \
        "${SCRIPT_DIR}/../target/$(uname -m)-unknown-linux-gnu/release/containerd-shim-kata-v2"; do
        if [[ -x "$candidate" ]]; then
            BINARY_PATH="$candidate"
            break
        fi
    done
fi

if [[ -z "$BINARY_PATH" || ! -f "$BINARY_PATH" ]]; then
    echo "error: runtime binary not found; build first with 'make -C hanzo build-runtime' or pass --binary PATH" >&2
    exit 1
fi

CONFIG_SRC_DIR=""
for candidate in \
    "${SCRIPT_DIR}/config" \
    "${SCRIPT_DIR}/share/defaults/hanzo-kvm"; do
    if [[ -f "${candidate}/configuration-clh.toml" ]]; then
        CONFIG_SRC_DIR="$candidate"
        break
    fi
done

if [[ -z "$CONFIG_SRC_DIR" ]]; then
    echo "error: missing configuration-clh.toml under ${SCRIPT_DIR}" >&2
    exit 1
fi

INSTALL_BIN_DIR="${DESTDIR}${PREFIX}/bin"
INSTALL_DEFAULTS_DIR="${DESTDIR}${PREFIX}/share/defaults/hanzo-kvm"
INSTALL_DROPIN_DIR="${INSTALL_DEFAULTS_DIR}/config.d"
INSTALL_SYSCONF_DROPIN_DIR="${DESTDIR}${SYSCONFDIR}/config.d"
INSTALL_CRI_BIN_DIR="${DESTDIR}${CRI_BIN_DIR}"

echo "Installing Hanzo KVM:"
echo "  binary:  ${BINARY_PATH} -> ${PREFIX}/bin/hanzo-kvm"
echo "  cri:     ${CRI_BIN_DIR}/containerd-shim-kvm-v2 -> ${PREFIX}/bin/hanzo-kvm"
echo "  configs: ${PREFIX}/share/defaults/hanzo-kvm/"

run install -d -m 0755 \
    "${INSTALL_BIN_DIR}" \
    "${INSTALL_DEFAULTS_DIR}" \
    "${INSTALL_DROPIN_DIR}" \
    "${INSTALL_SYSCONF_DROPIN_DIR}" \
    "${INSTALL_CRI_BIN_DIR}"

run install -m 0755 "${BINARY_PATH}" "${INSTALL_BIN_DIR}/hanzo-kvm"

# containerd's CRI v2 plugin resolves `runtime_type = "io.containerd.kvm.v2"`
# by searching $PATH for the fixed binary name `containerd-shim-kvm-v2`.
run ln -sfn "${PREFIX}/bin/hanzo-kvm" "${INSTALL_CRI_BIN_DIR}/containerd-shim-kvm-v2"

run install -m 0644 \
    "${CONFIG_SRC_DIR}/configuration-clh.toml" \
    "${INSTALL_DEFAULTS_DIR}/configuration-clh.toml"
run ln -sfn "configuration-clh.toml" "${INSTALL_DEFAULTS_DIR}/configuration.toml"

shopt -s nullglob
dropins=("${CONFIG_SRC_DIR}/config.d/"*.toml)
shopt -u nullglob
for dropin in "${dropins[@]}"; do
    run install -m 0644 "${dropin}" "${INSTALL_DROPIN_DIR}/$(basename "${dropin}")"
done

cat <<EOF

Hanzo KVM installed successfully.

Add the following runtime handler to /etc/containerd/config.toml and restart containerd:

# containerd 1.7 (config version = 2)
[plugins."io.containerd.grpc.v1.cri".containerd.runtimes.kvm]
  runtime_type = "io.containerd.kvm.v2"
  privileged_without_host_devices = true
  pod_annotations = ["io.katacontainers.*"]
  [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.kvm.options]
    ConfigPath = "${PREFIX}/share/defaults/hanzo-kvm/configuration.toml"

# containerd 2.x (config version = 3)
[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.kvm]
  runtime_type = "io.containerd.kvm.v2"
  privileged_without_host_devices = true
  pod_annotations = ["io.katacontainers.*"]
  [plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.kvm.options]
    ConfigPath = "${PREFIX}/share/defaults/hanzo-kvm/configuration.toml"

Then label KVM-capable nodes and apply the RuntimeClass:
  kubectl label node <node> hanzo.ai/kvm=true
  kubectl apply -f ${SCRIPT_DIR}/k8s/runtimeclass-kvm.yaml
EOF
