# Kubernetes lifecycle instructions

This public repository owns native Kubernetes installation, upgrades, security inspection, troubleshooting and local lifecycle operations on existing Ubuntu hosts. Learning exercises and optional add-ons belong in naren4b/learn under kubernetes/.

Keep three main scripts for install, upgrade and management. Keep defaults minimal and configurations at the top in lab.conf. Keep README short; put advanced guidance in OPERATIONS.md. Preserve single-node defaults, optional manual workers and explicit destructive confirmation. Keep security checks read-only unless the owner approves a specific change. Never commit kubeconfigs, keys, tokens, secrets or unredacted logs. Do not execute host changes or provision paid infrastructure without explicit approval. Use task branches and owner-reviewed PRs. Record actual tests and distinguish offline checks from live validation.
