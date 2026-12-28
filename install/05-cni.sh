#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
stage_main() (
  require_root; require_api
  provider=$(resolve_cni)
  bash "$LAB_ROOT/install/05-$provider.sh"
)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  stage_main "$@"
fi
