#!/usr/bin/env bash
# Prerequisites: see traefik.sh. Gateway API CRDs installed before controller.
exec bash "$(dirname "$0")/traefik.sh" gateway
