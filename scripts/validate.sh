#!/bin/bash
# Validation script: Check Canarytokens deployment health
# Usage: ./scripts/validate.sh

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
ANSIBLE_INVENTORY="$REPO_ROOT/ansible/inventory/ludus.ini"
ANSIBLE_PLAYBOOK="$REPO_ROOT/ansible/playbooks/validate.yml"

echo "=== Canarytokens Deployment Validation ==="
echo ""

cd "$REPO_ROOT"
ansible-playbook -i "$ANSIBLE_INVENTORY" "$ANSIBLE_PLAYBOOK"

echo ""
echo "=== Validation complete ==="
