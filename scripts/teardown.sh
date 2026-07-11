#!/bin/bash
# Teardown script: Remove Canarytokens deployment
# Usage: ./scripts/teardown.sh

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
ANSIBLE_INVENTORY="$REPO_ROOT/ansible/inventory/ludus.ini"
ANSIBLE_PLAYBOOK="$REPO_ROOT/ansible/playbooks/teardown.yml"

echo "=== Canarytokens Deployment Teardown ==="
echo ""

read -p "Are you sure you want to tear down the Canarytokens deployment? (yes/no) " -r
echo
if [[ $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
    cd "$REPO_ROOT"
    ansible-playbook -i "$ANSIBLE_INVENTORY" "$ANSIBLE_PLAYBOOK"
    echo ""
    echo "=== Teardown complete ==="
else
    echo "Teardown cancelled."
    exit 1
fi
