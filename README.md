# Vault Lease Analyzer

A command-line utility that generates a comprehensive report of active leases in a HashiCorp Vault instance, broken down by mount point and role.

## Features

- Reports active lease counts across all secret engine mounts
- Breaks down leases by lease prefix within each mount (`creds/<role>`, `sts/<role>`, `issue/<role>`, auth logins, ...)
- Displays a hierarchical tree view of lease distribution
- Calculates per-mount and grand totals

## Prerequisites

- [HashiCorp Vault CLI](https://developer.hashicorp.com/vault/docs/commands) installed and in your `PATH`
- [jq](https://jqlang.github.io/jq/) installed and in your `PATH`
- An authenticated Vault session (e.g. `VAULT_ADDR` and `VAULT_TOKEN` set)
- Bash 3.2+ (stock macOS bash works)

### Required permissions

```hcl
path "sys/leases/lookup/*" { capabilities = ["list", "sudo"] }
# Optional: exact per-mount grouping for nested mounts (e.g. team/dev/)
path "sys/mounts" { capabilities = ["read"] }
path "sys/auth"   { capabilities = ["read"] }
```

Without `sys/mounts`/`sys/auth`, leases are grouped by first path segment and a warning is printed.

### Exit codes

| Code | Meaning |
|------|---------|
| 0 | Report complete |
| 1 | Setup error (missing tool, cannot list `sys/leases/lookup`) |
| 3 | Report incomplete: some lease prefixes could not be listed (they're listed at the end of the report) |

## Usage

```bash
chmod +x count_leases_v2.sh
./count_leases_v2.sh
```

Make sure your Vault environment is configured before running:

```bash
export VAULT_ADDR="https://your-vault-server:8200"
export VAULT_TOKEN="your-token"
./count_leases_v2.sh
```

## Example Output

```
=== Vault Lease Report ===
Time: Mon Feb  2 10:00:00 UTC 2026

Mount: auth/approle
  ├─ login: 6 leases
  └─ Total for auth/approle: 6 leases

Mount: database
  ├─ creds/mysql-role: 8 leases
  ├─ creds/postgres-role: 15 leases
  └─ Total for database: 23 leases

=== Grand Total ===
Total: 29 leases
```

## How It Works

1. Recursively walks `sys/leases/lookup` in a single pass (keys ending in `/` are prefixes, everything else is a lease ID)
2. Records each prefix that directly holds leases, with its count
3. Groups each prefix under the longest matching mount path from `vault secrets list` / `vault auth list`
4. Distinguishes empty listings from errors (e.g. 403); any prefix that couldn't be listed is reported and the script exits 3

## License

MIT
