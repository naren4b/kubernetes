# Run from kubernetes/. Configuration: lab.conf; sudo make VAR=value target for overrides.
SHELL := /bin/bash
ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
SUDO := $(if $(filter 0,$(shell id -u)),,sudo)
.DEFAULT_GOAL := help
.PHONY: help cluster worker join-token cli helm storage ingress gateway cert-manager status test restart destroy reinstall check
help:
	@printf '%s\n' 'cluster worker join-token cli helm storage ingress gateway cert-manager' 'status test restart destroy reinstall check' 'Destructive targets require CONFIRM=yes.'
cluster:
	$(SUDO) bash "$(ROOT)/bootstrap/cluster.sh" install
worker:
	$(SUDO) bash "$(ROOT)/bootstrap/cluster.sh" worker
join-token:
	$(SUDO) bash "$(ROOT)/operations/join-token.sh"
cli:
	bash "$(ROOT)/addons/cli.sh"
helm storage ingress gateway cert-manager:
	$(SUDO) bash "$(ROOT)/addons/$@.sh"
status test restart:
	$(SUDO) bash "$(ROOT)/operations/$@.sh"
destroy reinstall:
	@test "$(CONFIRM)" = yes || { echo 'Destructive action: use CONFIRM=yes'; exit 2; }
	$(SUDO) bash "$(ROOT)/bootstrap/cluster.sh" $(if $(filter destroy,$@),reset,reinstall) --yes
check:
	bash "$(ROOT)/tests/check.sh"
