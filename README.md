# Hanzo KVM (`hanzo-kvm`)

Hanzo's owned, Cloud Hypervisor-only KVM container runtime for Kubernetes and
containerd.

> **Transitional Runtime Notice**
>
> `hanzoai/kvm` (`hanzo-kvm`) is Hanzo's transitional owned KVM runtime (built
> on the upstream Rust `runtime-rs` runtime with Cloud Hypervisor, `virtiofsd`,
> and Hanzo's hardened seccomp/reclaim/budget drop-ins) while `hanzoai/vm`'s
> greenfield **`hanzo-container`** (`crates/hanzo-container`) crate is built and
> benchmarked head-to-head to supersede it behind the exact same
> `RuntimeClass: kvm` (`io.containerd.kvm.v2`, node label `hanzo.ai/kvm=true`).
>
> This repository is cleanly branded as **`hanzo-kvm`** so infrastructure
> runtime ownership is unambiguous and distinct from the Hanzo Kata agentic
> product.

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
