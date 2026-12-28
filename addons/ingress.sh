#!/usr/bin/env bash
# Prerequisites: see traefik.sh. Configurable ports and chart in lab.conf.
exec bash "$(dirname "$0")/traefik.sh" ingress
