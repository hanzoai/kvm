# Copyright Hanzo AI Inc.
# SPDX-License-Identifier: Apache-2.0
#
# Hanzo KVM (Cloud Hypervisor-only) build, test, verify, and packaging rules.

SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

ROOT_DIR := $(abspath $(CURDIR)/..)
RUNTIME_RS_DIR := $(ROOT_DIR)/src/runtime-rs
VERSION := $(shell tr -d '[:space:]' < $(ROOT_DIR)/VERSION)
COMMIT := $(shell git -C $(ROOT_DIR) rev-parse --short=10 HEAD 2>/dev/null || echo unknown)

ARCH ?= $(shell uname -m)
ifeq ($(ARCH),x86_64)
	GOARCH := amd64
	TRIPLE ?= x86_64-unknown-linux-gnu
else ifeq ($(ARCH),amd64)
	GOARCH := amd64
	TRIPLE ?= x86_64-unknown-linux-gnu
else ifeq ($(ARCH),aarch64)
	GOARCH := arm64
	TRIPLE ?= aarch64-unknown-linux-gnu
else ifeq ($(ARCH),arm64)
	GOARCH := arm64
	TRIPLE ?= aarch64-unknown-linux-gnu
else
	$(error Unsupported ARCH=$(ARCH); expected x86_64/amd64 or aarch64/arm64)
endif

PREFIX ?= /opt/hanzo-kvm
BUILD_TYPE ?= release
CARGO_BUILD_JOBS ?= 4
DIST_DIR ?= $(CURDIR)/dist
STAGE_DIR := $(DIST_DIR)/stage
TARBALL := $(DIST_DIR)/hanzo-kvm-$(VERSION)-linux-$(GOARCH).tar.gz

CARGO_PROFILE_FLAG := $(if $(filter release,$(BUILD_TYPE)),--release,)
TARGET_BIN := $(ROOT_DIR)/target/$(TRIPLE)/$(BUILD_TYPE)/containerd-shim-kata-v2

.PHONY: help generate-config-rs build-runtime test-runtime verify-config package-clh clean

help:
	@echo "Hanzo KVM packaging targets:"
	@echo "  build-runtime   Build Cloud Hypervisor-only runtime-rs binary -> dist/bin/hanzo-kvm"
	@echo "  test-runtime    Run Rust unit tests for config lookup, drop-ins, and CLH validation"
	@echo "  verify-config   Validate TOML configs, merged drop-ins, RuntimeClass YAML, and install.sh"
	@echo "  package-clh     Build runtime + verify configs + produce $(notdir $(TARBALL))"
	@echo "  clean           Remove hanzo/dist artifacts"

generate-config-rs:
	@rm -f $(RUNTIME_RS_DIR)/crates/shim/src/config.rs
	@$(MAKE) -C $(RUNTIME_RS_DIR) \
		ARCH=$(ARCH) \
		CLHCMD=cloud-hypervisor \
		PROJECT_NAME="Hanzo KVM" \
		CONTAINERD_RUNTIME_NAME="io.containerd.kvm.v2" \
		RUNTIME_NAME="hanzo-kvm" \
		BINDIR="$(PREFIX)/bin" \
		crates/shim/src/config.rs

build-runtime: generate-config-rs
	@mkdir -p $(DIST_DIR)/bin
	@cd $(ROOT_DIR) && cargo build \
		-p runtime-rs \
		--target $(TRIPLE) \
		$(CARGO_PROFILE_FLAG) \
		--no-default-features \
		--features cloud-hypervisor \
		-j $(CARGO_BUILD_JOBS)
	@install -m 0755 $(TARGET_BIN) $(DIST_DIR)/bin/hanzo-kvm
	@echo "Built $(DIST_DIR)/bin/hanzo-kvm (version=$(VERSION) commit=$(COMMIT) target=$(TRIPLE))"

test-runtime: generate-config-rs
	@cd $(ROOT_DIR) && cargo test \
		-p kata-types \
		-p common \
		-j $(CARGO_BUILD_JOBS)

verify-config:
	@python3 $(CURDIR)/verify-config.py
	@bash -n $(CURDIR)/install.sh
	@if command -v shellcheck >/dev/null 2>&1; then shellcheck $(CURDIR)/install.sh; fi
	@echo "OK: install.sh syntax verified"

package-clh: build-runtime verify-config
	@rm -rf $(STAGE_DIR)
	@mkdir -p $(STAGE_DIR)/bin $(STAGE_DIR)/share/defaults/hanzo-kvm/config.d $(STAGE_DIR)/k8s
	@install -m 0755 $(DIST_DIR)/bin/hanzo-kvm $(STAGE_DIR)/bin/hanzo-kvm
	@install -m 0644 $(CURDIR)/config/configuration-clh.toml $(STAGE_DIR)/share/defaults/hanzo-kvm/configuration-clh.toml
	@ln -sfn configuration-clh.toml $(STAGE_DIR)/share/defaults/hanzo-kvm/configuration.toml
	@install -m 0644 $(CURDIR)/config/config.d/*.toml $(STAGE_DIR)/share/defaults/hanzo-kvm/config.d/
	@install -m 0644 $(CURDIR)/k8s/runtimeclass-kvm.yaml $(STAGE_DIR)/k8s/runtimeclass-kvm.yaml
	@install -m 0755 $(CURDIR)/install.sh $(STAGE_DIR)/install.sh
	@install -m 0644 $(ROOT_DIR)/LICENSE $(STAGE_DIR)/LICENSE
	@install -m 0644 $(ROOT_DIR)/NOTICE $(STAGE_DIR)/NOTICE
	@tar -C $(STAGE_DIR) -czf $(TARBALL) .
	@echo "Packaged $(TARBALL)"

clean:
	@rm -rf $(DIST_DIR)
