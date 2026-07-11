# Canarytokens Ludus v2 Blueprint

## What this is

**Blueprint ID:** `canary-token-platform`
**Name:** `Canarytokens Platform`
**Owner:** `JM` · **Created:** 2026-07-11

A Ludus **v2 blueprint** is a snapshot of a range's **configuration** (the range
YAML), not a VM disk image. This blueprint captures the CANARYTOKENS range:
a single **Ubuntu 24.04** VM (`{{ range_id }}-canarytokens`, 4 vCPU / 8 GB, VLAN
10, last octet .30).

> **Important:** the blueprint is the *infrastructure config only* — a bare
> Ubuntu VM. **Docker and the Canarytokens app are NOT baked in.** They are
> installed by the Ansible in `../ansible` (`docker_host` + `canarytokens_app`).
> This keeps the blueprint lightweight and always pulls current Canarytokens
> images at deploy time.

## How it was created (for the record)

Via the Ludus v2 API (`createBlueprintFromRange`), sourcing the live
`CANARYTOKENS` range:

```jsonc
POST /blueprints/from-range
{
  "blueprintID": "canary-token-platform",
  "name": "Canarytokens Platform",
  "description": "Thinkst Canarytokens ... on an Ubuntu 24.04 Docker host ...",
  "rangeID": "CANARYTOKENS"
}
```

Equivalent Ludus CLI:

```bash
ludus blueprint from-range --range CANARYTOKENS \
  --id canary-token-platform --name "Canarytokens Platform"
ludus blueprint list          # verify it appears
```

## Using the blueprint (deploy Canarytokens elsewhere)

Three steps: **apply → deploy → Ansible**.

### 1. Apply the blueprint to a target range

This writes the blueprint's config into the target range. IPs auto-map to the
target range's subnet (`10.<rangeNumber>.10.30`).

```bash
# CLI
ludus blueprint apply canary-token-platform --range <TARGET_RANGE>
```

```jsonc
// or API
POST /blueprints/canary-token-platform/apply
{ "rangeID": "<TARGET_RANGE>", "force": false }
```

### 2. Deploy the range (build the VM)

```bash
ludus range deploy            # for the target range/user
# wait for rangeState: SUCCESS
```

### 3. Deploy the Canarytokens app with Ansible

Point the inventory at the new host and run the playbook (see the main
[README](../README.md) for full detail, including the port-53 handling that the
`docker_host` role performs automatically):

```bash
# Edit ansible/inventory/ludus.ini + group_vars/all.yml for the new range
#   (ludus_range_number, canarytokens_host_ip = 10.<rangeNumber>.10.30)
ansible-playbook -i ansible/inventory/ludus.ini ansible/playbooks/deploy.yml
ansible-playbook -i ansible/inventory/ludus.ini ansible/playbooks/validate.yml
```

Access: `http://10.<rangeNumber>.10.30/generate`

> **Cross-range access:** if you drive Ansible from a host on a *different* Ludus
> range, add the inter-range router ACCEPT rule described in the main README
> (§ *Cross-range networking*). This is not part of the blueprint (blueprints
> capture VM config, not router firewall state).

## Updating the blueprint

Blueprints snapshot config at creation time. To capture changes (e.g. a bigger
VM, extra VMs, added roles), modify the source range and re-create under a new
ID:

```bash
ludus blueprint from-range --range CANARYTOKENS \
  --id canary-token-platform-v2 --name "Canarytokens Platform v2"
```

Then document the change here and tell your team which ID to use. Blueprint IDs
are global across the Ludus install — use descriptive, versioned names.

## Notes

- **List / inspect:** `ludus blueprint list`, `ludus blueprint config
  canary-token-platform`.
- **Range-agnostic:** the blueprint auto-assigns IPs/hostnames from the target
  range; no manual IP edits in the config needed.
- **Admin/ownership:** this blueprint is owned by `JM`. Share it with other
  Ludus users/groups via the blueprint share endpoints if they need to apply it.
