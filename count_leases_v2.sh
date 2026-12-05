#!/usr/bin/env bash
# Report active Vault leases grouped by mount and by lease prefix (role path).
# Walks sys/leases/lookup recursively in a single pass.

set -uo pipefail

for bin in vault jq; do
    command -v "$bin" >/dev/null || { echo "error: $bin not found in PATH" >&2; exit 1; }
done

# Print the JSON array of keys under a lookup prefix, or [] if the prefix
# is empty / missing (vault list exits 2 with no output in that case).
list_keys() {
    vault list -format=json "sys/leases/lookup/$1" 2>/dev/null || echo '[]'
}

# Recursively walk a prefix. For every prefix that directly holds lease IDs,
# print "<prefix><TAB><count>". Sub-prefixes end in "/", lease IDs don't.
walk() {
    local prefix="$1" keys count sub
    keys=$(list_keys "$prefix")
    count=$(jq '[.[] | select(endswith("/") | not)] | length' <<<"$keys")
    (( count > 0 )) && printf '%s\t%d\n' "${prefix%/}" "$count"
    while read -r sub; do
        [[ -n "$sub" ]] && walk "${prefix}${sub}"
    done < <(jq -r '.[] | select(endswith("/"))' <<<"$keys")
}

# Fail loudly if the top level itself can't be listed (auth/permissions).
if ! vault list -format=json sys/leases/lookup >/dev/null 2>&1; then
    if ! vault token lookup >/dev/null 2>&1; then
        echo "error: cannot reach Vault or token is invalid (check VAULT_ADDR/VAULT_TOKEN)" >&2
        exit 1
    fi
fi

echo "=== Vault Lease Report ==="
echo "Time: $(date)"
echo ""

# Collect results in the current shell (no pipe-into-while subshell), so
# totals survive the loop.
mapfile -t results < <(walk "")

if (( ${#results[@]} == 0 )); then
    echo "No active leases found."
    echo ""
    echo "=== Grand Total ==="
    echo "Total: 0 leases"
    exit 0
fi

declare -A mount_totals=()
mounts=()
grand_total=0

# Mount = first path segment, or first two for auth/ (e.g. auth/approle).
mount_of() {
    local p="$1"
    if [[ "$p" == auth/* ]]; then
        cut -d/ -f1-2 <<<"$p"
    else
        cut -d/ -f1 <<<"$p"
    fi
}

for line in "${results[@]}"; do
    path="${line%%$'\t'*}"
    count="${line##*$'\t'}"
    mount=$(mount_of "$path")
    if [[ -z "${mount_totals[$mount]+x}" ]]; then
        mount_totals[$mount]=0
        mounts+=("$mount")
    fi
    mount_totals[$mount]=$(( mount_totals[$mount] + count ))
    grand_total=$(( grand_total + count ))
done

for mount in "${mounts[@]}"; do
    echo "Mount: ${mount}"
    for line in "${results[@]}"; do
        path="${line%%$'\t'*}"
        count="${line##*$'\t'}"
        [[ "$(mount_of "$path")" == "$mount" ]] || continue
        sub="${path#"$mount"}"
        sub="${sub#/}"
        echo "  ├─ ${sub:-(root)}: ${count} leases"
    done
    echo "  └─ Total for ${mount}: ${mount_totals[$mount]} leases"
    echo ""
done

echo "=== Grand Total ==="
echo "Total: ${grand_total} leases"
