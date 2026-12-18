#!/usr/bin/env python3
# Copyright Hanzo AI Inc.
# SPDX-License-Identifier: Apache-2.0
"""Validate Hanzo KVM TOML configs, merged drop-ins, and Kubernetes manifests."""

from __future__ import annotations

import pathlib
import sys
import tomllib


def deep_merge(base: dict, override: dict) -> dict:
    for key, val in override.items():
        if isinstance(val, dict) and isinstance(base.get(key), dict):
            deep_merge(base[key], val)
        else:
            base[key] = val
    return base


def main() -> int:
    root = pathlib.Path(__file__).resolve().parent
    base_path = root / "config" / "configuration-clh.toml"
    dropin_dir = root / "config" / "config.d"
    rc_path = root / "k8s" / "runtimeclass-kvm.yaml"

    merged = tomllib.loads(base_path.read_text(encoding="utf-8"))
    dropins = sorted(dropin_dir.glob("*.toml"))
    expected_dropins = ["50-reclaim.toml", "60-budget.toml", "70-seccomp.toml"]
    actual_dropins = [p.name for p in dropins]
    assert actual_dropins == expected_dropins, (
        f"unexpected drop-ins: {actual_dropins} != {expected_dropins}"
    )

    for path in dropins:
        deep_merge(merged, tomllib.loads(path.read_text(encoding="utf-8")))

    assert list(merged["hypervisor"].keys()) == ["clh"], (
        f"expected clh-only hypervisor table, got {list(merged['hypervisor'].keys())}"
    )
    clh = merged["hypervisor"]["clh"]
    rt = merged["runtime"]

    assert clh["path"].startswith("/opt/hanzo-kvm/"), clh["path"]
    assert clh["kernel"].startswith("/opt/hanzo-kvm/"), clh["kernel"]
    assert clh["image"].startswith("/opt/hanzo-kvm/"), clh["image"]
    assert clh["virtio_fs_daemon"].startswith("/opt/hanzo-kvm/"), clh["virtio_fs_daemon"]
    assert clh["shared_fs"] == "virtio-fs", clh["shared_fs"]
    assert clh["reclaim_guest_freed_memory"] is True
    assert clh["disable_seccomp"] is False
    assert clh["disable_nested_virtualization"] is True
    assert clh["overhead_vcpus"] == 0.2
    assert clh["overhead_memory"] == 32
    assert clh["default_maxvcpus"] == 8
    assert clh["default_maxmemory"] == 8192

    assert rt["hypervisor_name"] == "clh"
    assert rt["disable_guest_seccomp"] is False
    assert rt["sandbox_cgroup_only"] is True
    assert rt["static_sandbox_resource_mgmt"] is True
    assert rt["enable_pprof"] is False

    rc_text = rc_path.read_text(encoding="utf-8")
    for required in (
        "apiVersion: node.k8s.io/v1",
        "kind: RuntimeClass",
        "name: kvm",
        "handler: kvm",
        'hanzo.ai/kvm: "true"',
        'cpu: "250m"',
        'memory: "130Mi"',
    ):
        assert required in rc_text, f"missing {required!r} in {rc_path}"

    try:
        import yaml  # type: ignore

        rc = yaml.safe_load(rc_text)
        assert rc["apiVersion"] == "node.k8s.io/v1"
        assert rc["kind"] == "RuntimeClass"
        assert rc["metadata"]["name"] == "kvm"
        assert rc["handler"] == "kvm"
        assert rc["scheduling"]["nodeSelector"]["hanzo.ai/kvm"] == "true"
        assert rc["overhead"]["podFixed"]["cpu"] == "250m"
        assert rc["overhead"]["podFixed"]["memory"] == "130Mi"
    except ImportError:
        pass

    print("OK: configuration-clh.toml + 3 drop-ins + runtimeclass-kvm.yaml verified")
    return 0


if __name__ == "__main__":
    sys.exit(main())
