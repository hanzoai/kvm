# Hanzo KVM (`hanzo-kvm`) — RETIRED / ARCHIVED

> [!WARNING]
> **RETIRED / ARCHIVED REPOSITORY**
>
> This transitional Kata Containers fork (`hanzoai/kvm` / `hanzo-kvm`) is **retired and archived**.
>
> It has been superseded by native **`hanzo-container`** in **[`hanzoai/vm`](https://git.hanzo.ai/hanzoai/vm)** (canonical origin `git.hanzo.ai/hanzoai/vm`; GitHub mirror [`github.com/hanzoai/vm`](https://github.com/hanzoai/vm), `crates/hanzo-container`) as the **sole canonical backend** for Kubernetes `RuntimeClass: kvm` (`io.containerd.kvm.v2`, node label `hanzo.ai/kvm=true`, [HIP-1146](https://hips.hanzo.ai/docs/hip-1146-sandbox-compute-primitive)).
>
> `hanzo-container` runs over native **`ZAP\x01`** (`zap+unix://` host control plane + `zap+vsock://` guest IPC, zero `ttrpc`, zero `protobuf`) and beat `hanzo-kvm` + Cloud Hypervisor `v51.1` head-to-head on live `/dev/kvm` (`dgx` ARM64, `n = 100` measured after `10` warm-ups, `0/100` failures, `2 vCPU / 1024 MiB RAM / 8 GiB` sparse ext4, guest kernel `6.12.17`, Hanzo Science Ledger `canonical: 855`):
>
> - **Cold start (`p50 / p95 / p99`)**: `239.67 / 485.36 / 578.49 ms` vs `252.81 / 794.71 / 972.23 ms` (**`1.05×` p50, `1.64×` p95, `1.68×` p99 faster**)
> - **Warm start (`p50 / p95 / p99`)**: `127.97 / 153.57 / 158.24 ms` vs `117.82 / 152.16 / 184.06 ms` (**`1.16×` faster p99**; Cloud Hypervisor excludes ~7–15 ms Kata shim + `virtiofsd`)
> - **Pause (`p50 / p95 / p99`)**: `0.14 / 0.37 / 0.71 ms` vs `1.56 / 1.81 / 2.82 ms` (**`11.1×` faster p50**)
> - **Resume (`p50 / p95 / p99`, `echo_ok_first_byte`, `memory_preserved=true`)**: `1.27 / 3.07 / 16.12 ms` vs `2.42 / 3.16 / 4.26 ms` (**`1.91×` faster p50**)
> - **Host RSS (`VmRSS` p50 / p95, `n = 200`)**: `49.78 / 55.29 MiB` (`46.59 MiB` idle, single process) vs `55.60 / 57.64 MiB` bare Cloud Hypervisor / `≥ 63.47 MiB` 3-process Kata stack (**`−21.6%` / `−13.69 MiB` per pod**)
> - **Binary footprint**: `1.55 MiB` (`hanzo-container`) / `7.15 MiB` (+`hanzo-vm`) vs `38.60 MiB` stripped `hanzo-kvm` / `524.95 MiB` `/opt/kata` (**`25×–338×` smaller**)
> - **Security superset**: single Rust process, zero `ttrpc`/protobuf, zero `virtiofsd`, seccomp + cgroup containment + guest isolation enforced.
>
> For external protobuf/gRPC boundary interoperability with ZAP, use **`zap-proto.io/protobuf`** (`zap-proto.io/protobuf/grpcbridge`); for mechanical CLI `.proto`/Go conversion, use **`zap-proto.io/pb2zap`**.
>
> Legacy `kata-clh` remains noted solely as a pre-cutover rollback during live k3s node rollout until nodes complete `infra/microvm/node/qualify-kvm-r9.sh` on live k3s. Do **not** deploy `hanzoai/kvm` on new nodes.

---

## Historical Reference (Archived)

Previously, `hanzoai/kvm` served as Hanzo's transitional Cloud Hypervisor-only KVM container runtime for Kubernetes and containerd (cleanly branded as `hanzo-kvm` to remain distinct from the Hanzo Kata agentic product). The sections below are preserved strictly for historical reference.

## Naming & Layout

| Concept | Value |
| --- | --- |
| Product / package / prefix | `hanzo-kvm` (`/opt/hanzo-kvm`, `/etc/hanzo-kvm`) |
| Kubernetes `RuntimeClass` | `kvm` (node selector `hanzo.ai/kvm=true`) |
| containerd runtime handler | `kvm` (`io.containerd.kvm.v2`) |
| Installed runtime binary | `/opt/hanzo-kvm/bin/hanzo-kvm` |
| CRI discovery symlink | `/usr/local/bin/containerd-shim-kvm-v2` -> `/opt/hanzo-kvm/bin/hanzo-kvm` (fixed name required by containerd's CRI binary discovery for `io.containerd.kvm.v2`) |
| Default config | `/opt/hanzo-kvm/share/defaults/hanzo-kvm/configuration.toml` (-> `configuration-clh.toml`) |
| Hardened drop-ins | `/opt/hanzo-kvm/share/defaults/hanzo-kvm/config.d/{50-reclaim,60-budget,70-seccomp}.toml` |
| Node-local overrides | `/etc/hanzo-kvm/configuration.toml` (takes precedence over `/opt/hanzo-kvm/...`) |

### Config lookup precedence

`hanzo-kvm` resolves its runtime configuration in the following order:

1. `HANZO_KVM_CONF_FILE` (or fallback `KATA_CONF_FILE`), restricted to shipped default paths.
2. containerd runtime `ConfigPath` option (`[plugins.*.containerd.runtimes.kvm.options]`).
3. First existing default path:
   - `/etc/hanzo-kvm/configuration.toml`
   - `/opt/hanzo-kvm/share/defaults/hanzo-kvm/configuration.toml`
   - `/usr/share/defaults/hanzo-kvm/configuration.toml`
   - Upstream fallback paths (`/etc/kata-containers/runtime-rs/configuration.toml`, etc.)

Drop-in files in `config.d/*.toml` adjacent to the selected `configuration.toml`
are merged in lexicographical order:

- `50-reclaim.toml` — enables Cloud Hypervisor virtio-balloon free-page reporting (`reclaim_guest_freed_memory = true`).
- `60-budget.toml` — enforces static sandbox sizing, cgroup containment, and per-VM CPU/memory ceilings aligned with `RuntimeClass: kvm` (`cpu: 250m`, `memory: 130Mi`).
- `70-seccomp.toml` — enforces host VMM seccomp (`disable_seccomp = false`) and guest container seccomp (`disable_guest_seccomp = false`), locking down unsafe pod annotations and debug hooks.

## Build, Test & Package

All Hanzo packaging lives under [`hanzo/`](hanzo/):

```bash
# Validate TOML configs, merged drop-ins, RuntimeClass YAML, and install.sh
make -C hanzo verify-config

# Run Rust config/drop-in/CLH unit tests
make -C hanzo test-runtime

# Build the Cloud Hypervisor-only Rust runtime binary -> hanzo/dist/bin/hanzo-kvm
make -C hanzo build-runtime

# Build + verify + create release tarball -> hanzo/dist/hanzo-kvm-<version>-linux-<arch>.tar.gz
make -C hanzo package-clh
```

## Install on a KVM Node

```bash
sudo ./hanzo/install.sh
```

`install.sh` installs `/opt/hanzo-kvm/bin/hanzo-kvm`, creates the containerd CRI
discovery symlink `/usr/local/bin/containerd-shim-kvm-v2`, installs the Cloud
Hypervisor default config and `config.d/` drop-ins under
`/opt/hanzo-kvm/share/defaults/hanzo-kvm/`, and prints the containerd config
snippet for `io.containerd.kvm.v2`.

Then label KVM-capable nodes and apply the `RuntimeClass`:

```bash
kubectl label node <node> hanzo.ai/kvm=true
kubectl apply -f hanzo/k8s/runtimeclass-kvm.yaml
```

## License & Attribution

Licensed under the [Apache License 2.0](LICENSE).

Derived from [Kata Containers](https://github.com/kata-containers/kata-containers).
See [NOTICE](NOTICE) for attribution and [UPSTREAM_README.md](UPSTREAM_README.md)
for the original upstream README.
