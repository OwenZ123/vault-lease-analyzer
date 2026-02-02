# Vault Lease Analyzer

A command-line utility that generates a comprehensive report of active leases in a HashiCorp Vault instance, broken down by mount point and role.

## Features

- Reports active lease counts across all secret engine mounts
- Breaks down leases by role within each mount's `creds/` path
- Displays a hierarchical tree view of lease distribution
- Calculates per-mount and grand totals

## Prerequisites

- [HashiCorp Vault CLI](https://developer.hashicorp.com/vault/docs/commands) installed and in your `PATH`
- [jq](https://jqlang.github.io/jq/) installed and in your `PATH`
- An authenticated Vault session (e.g. `VAULT_ADDR` and `VAULT_TOKEN` set)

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

Mount: database
  ├─ postgres-role: 15 leases
  ├─ mysql-role: 8 leases
  └─ Total for database: 23 leases

Mount: aws
  ├─ dev-role: 5 leases
  └─ Total for aws: 5 leases

=== Grand Total ===
Total: 28 leases
```

## How It Works

1. Lists all mounts under `sys/leases/lookup`
2. For each mount, checks if a `creds/` subdirectory exists
3. Enumerates roles under `creds/` and counts the active leases for each
4. Aggregates counts per mount and across the entire Vault instance

## License

MIT
