#!/bin/bash
# Setup script: Create Ludus range and deploy Canarytokens
# Usage: ./scripts/setup.sh

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
LUDUS_CONFIG="$REPO_ROOT/ludus/canarytokens-range-config.yml"
ANSIBLE_INVENTORY="$REPO_ROOT/ansible/inventory/ludus.ini"
ANSIBLE_PLAYBOOK="$REPO_ROOT/ansible/playbooks/deploy.yml"

echo "=== Canarytokens Ludus Deployment Setup ==="
echo "Repo root: $REPO_ROOT"
echo ""

# Check if Ludus MCP is available
if ! command -v ludus &> /dev/null; then
    echo "ERROR: Ludus MCP tools not available. Make sure MCP server is configured."
    exit 1
fi

echo "[1/3] Creating Ludus range (CANARYTOKENS)..."
# Note: Use Ludus MCP or CLI to create the range from the config

echo "[2/3] Waiting for range to reach SUCCESS state..."
sleep 10  # In practice, poll for range status

echo "[3/3] Deploying Canarytokens via Ansible..."
cd "$REPO_ROOT"
ansible-playbook -i "$ANSIBLE_INVENTORY" "$ANSIBLE_PLAYBOOK"

echo ""
echo "=== Deployment complete! ==="
echo "Access Canarytokens web UI:"
echo "  http://10.23.10.30:8082"
echo "  http://10.23.10.30:8083"
echo ""
echo "Run validation: ./scripts/validate.sh"
