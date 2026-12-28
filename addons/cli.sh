#!/usr/bin/env bash
# Prerequisites: kubectl, login user (root supported), sudo if needed.
source "$(dirname "$0")/../lib/common.sh"
[[ $EUID != 0 || -z ${SUDO_USER:-} || $SUDO_USER == root ]] || die "Run make cli as your login user, without sudo."
need kubectl
sudo_cmd=()
[[ $EUID == 0 ]] || sudo_cmd=(sudo)
"${sudo_cmd[@]}" apt-get update
"${sudo_cmd[@]}" apt-get install -y bash-completion
touch "$HOME/.bashrc"
append_once() { grep -Fqx -- "$1" "$HOME/.bashrc" || printf '\n%s\n' "$1" >>"$HOME/.bashrc"; }
append_once 'if ! declare -F _init_completion >/dev/null && [[ -r /usr/share/bash-completion/bash_completion ]]; then source /usr/share/bash-completion/bash_completion; fi'
append_once 'source <(kubectl completion bash)'
append_once 'alias k=kubectl'
append_once 'complete -o default -F __start_kubectl k'
bash -n "$HOME/.bashrc"
echo 'Run: source ~/.bashrc'
