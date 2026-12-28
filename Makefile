# Configuration: lab.conf. Use sudo make VAR=value target for overrides.
SHELL := /bin/bash
ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
SUDO := $(if $(filter 0,$(shell id -u)),,sudo)
.DEFAULT_GOAL := help
.PHONY: help install cluster upgrade worker join-token status test security troubleshoot restart reset destroy reinstall check prereq prepare runtime packages control-plane cni cli metrics logs
help:
	@printf '%s\n' 'install (alias: cluster) | upgrade | worker | join-token' 'status | test | security | troubleshoot | restart | reset | reinstall | check' 'Upgrade: make upgrade UPGRADE_PACKAGE_VERSION=<exact-version> CONFIRM=yes' 'Install stages: prereq | prepare | runtime | packages | control-plane | cni | cli | metrics | logs' 'Destructive targets require CONFIRM=yes.'
install cluster:
	$(SUDO) bash "$(ROOT)/install-kubernetes.sh"
# Individual stages are for diagnosis/resume; run in order.
prereq:
	$(SUDO) bash "$(ROOT)/install.sh"
prepare:
	$(SUDO) bash "$(ROOT)/install/01-prepare-os.sh"
runtime:
	$(SUDO) bash "$(ROOT)/install/02-containerd.sh"
packages:
	$(SUDO) bash "$(ROOT)/install/03-kubernetes-packages.sh"
control-plane:
	$(SUDO) bash "$(ROOT)/install/04-control-plane.sh"
cni:
	$(SUDO) bash "$(ROOT)/install/05-cni.sh"
cli:
	$(SUDO) bash "$(ROOT)/install/06-cli.sh"
metrics:
	$(SUDO) bash "$(ROOT)/install/07-metrics-server.sh"
logs:
	$(SUDO) bash -c 'source "$(ROOT)/lab.conf"; ls -lt "$$INSTALL_LOG_DIR"'
upgrade:
	@test "$(CONFIRM)" = yes && test -n "$(UPGRADE_PACKAGE_VERSION)" || { echo 'Set UPGRADE_PACKAGE_VERSION and CONFIRM=yes after backing up'; exit 2; }
	$(SUDO) bash "$(ROOT)/upgrade-kubernetes.sh" "$(UPGRADE_PACKAGE_VERSION)" --yes
worker:
	$(SUDO) bash "$(ROOT)/install-kubernetes.sh" worker
join-token:
	$(SUDO) bash "$(ROOT)/manage-kubernetes.sh" join-token
status test security troubleshoot restart:
	$(SUDO) bash "$(ROOT)/manage-kubernetes.sh" $@
reset destroy reinstall:
	@test "$(CONFIRM)" = yes || { echo 'Destructive action: use CONFIRM=yes'; exit 2; }
	$(SUDO) bash "$(ROOT)/manage-kubernetes.sh" $(if $(filter reset destroy,$@),reset,reinstall) --yes
check:
	bash "$(ROOT)/tests/check.sh"
