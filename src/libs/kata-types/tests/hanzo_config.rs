// Copyright Hanzo AI Inc.
//
// SPDX-License-Identifier: Apache-2.0

use std::path::PathBuf;

use kata_types::config::TomlConfig;

#[test]
fn hanzo_clh_config_and_dropins_parse_into_toml_config() {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let config_path = manifest_dir
        .join("../../../hanzo/config/configuration-clh.toml")
        .canonicalize()
        .expect("hanzo/config/configuration-clh.toml should exist");

    let (cfg, loaded_path) = TomlConfig::load_raw_from_file(&config_path)
        .expect("hanzo/config/configuration-clh.toml + config.d/*.toml should parse cleanly");
    assert_eq!(loaded_path, config_path);

    assert_eq!(cfg.hypervisor.len(), 1, "expected Cloud Hypervisor only");
    let clh = cfg
        .hypervisor
        .get("clh")
        .expect("missing [hypervisor.clh] table");

    assert_eq!(clh.path, "/opt/hanzo-kvm/bin/cloud-hypervisor");
    assert_eq!(
        clh.boot_info.kernel,
        "/opt/hanzo-kvm/share/hanzo-kvm/vmlinux.container"
    );
    assert_eq!(
        clh.boot_info.image,
        "/opt/hanzo-kvm/share/hanzo-kvm/hanzo-kvm.img"
    );
    assert_eq!(clh.shared_fs.shared_fs.as_deref(), Some("virtio-fs"));
    assert_eq!(
        clh.shared_fs.virtio_fs_daemon,
        "/opt/hanzo-kvm/libexec/virtiofsd"
    );

    // 50-reclaim.toml
    assert!(clh.device_info.reclaim_guest_freed_memory);
    assert!(!clh.memory_info.enable_mem_prealloc);

    // 60-budget.toml
    assert_eq!(clh.cpu_info.default_vcpus, 1.0);
    assert_eq!(clh.cpu_info.overhead_vcpus, 0.2);
    assert_eq!(clh.cpu_info.default_maxvcpus, 8);
    assert_eq!(clh.memory_info.default_memory, 512);
    assert_eq!(clh.memory_info.overhead_memory, 32);
    assert_eq!(clh.memory_info.default_maxmemory, 8192);
    assert_eq!(clh.cpu_info.disable_nested_virtualization, Some(true));

    // 70-seccomp.toml
    assert!(!clh.security_info.disable_seccomp);
    assert!(!cfg.runtime.disable_guest_seccomp);
    assert!(!cfg.runtime.enable_pprof);
    assert!(cfg.runtime.sandbox_cgroup_only);
    assert!(cfg.runtime.static_sandbox_resource_mgmt);
    assert_eq!(cfg.runtime.hypervisor_name, "clh");
}

#[test]
fn default_runtime_configurations_prioritize_hanzo_kvm() {
    let paths = TomlConfig::get_default_config_file_list();
    assert_eq!(paths[0], PathBuf::from("/etc/hanzo-kvm/configuration.toml"));
    assert_eq!(
        paths[1],
        PathBuf::from("/opt/hanzo-kvm/share/defaults/hanzo-kvm/configuration.toml")
    );
    assert_eq!(
        paths[2],
        PathBuf::from("/usr/share/defaults/hanzo-kvm/configuration.toml")
    );
}
