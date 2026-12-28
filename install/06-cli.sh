#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

configure_bash_completion() {
  # Edit only as the intended login user, not as root on their behalf.
  runuser -u "$LAB_USER" -- env HOME="$LAB_HOME" bash --noprofile --norc -s <<'CLI_SETUP'
set -Eeuo pipefail
rc="$HOME/.bashrc"
touch "$rc"
bash -n "$rc"
if grep -Fqx '# BEGIN Kubernetes lab CLI' "$rc"; then
  grep -Fqx '# END Kubernetes lab CLI' "$rc" || { echo 'Incomplete Kubernetes CLI block in .bashrc' >&2; exit 1; }
else
  cat >> "$rc" <<'BASHRC'

# BEGIN Kubernetes lab CLI
if command -v kubectl >/dev/null 2>&1; then
  if ! declare -F _init_completion >/dev/null && [[ -r /usr/share/bash-completion/bash_completion ]]; then
    source /usr/share/bash-completion/bash_completion
  fi
  source <(kubectl completion bash)
  alias k=kubectl
  complete -o default -F __start_kubectl k
fi
# END Kubernetes lab CLI
BASHRC
fi
bash -n "$rc"
CLI_SETUP
}

stage_main() (
require_root; require_api; need kubectl runuser
[[ -n $LAB_HOME && -d $LAB_HOME ]] || die "Invalid login user home."
install_prerequisite_tools
configure_bash_completion
echo "CLI configured for $LAB_USER. In that user's interactive Bash session run: source ~/.bashrc"
if [[ ! -f $LAB_HOME/.kube/config ]]; then
  echo "No kubeconfig for $LAB_USER. An administrator must authorize and configure access separately."
fi
)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  run_logged_stage "06-cli" "$0" "$@"
fi
