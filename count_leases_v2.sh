#!/usr/bin/env bash
# Report active Vault leases grouped by mount and by lease prefix (role path).
# Walks sys/leases/lookup recursively in a single pass.
#
# Compatible with Bash 3.2 (stock macOS): no mapfile, no associative arrays.
#
# Exit codes:
#   0  report is complete
#   1  setup error (missing tools, cannot list sys/leases/lookup)
#   3  report is INCOMPLETE: some lease prefixes could not be listed

set -uo pipefail

for bin in vault jq awk; do
    command -v "$bin" >/dev/null || { echo "error: $bin not found in PATH" >&2; exit 1; }
done

tmp=$(mktemp -d "${TMPDIR:-/tmp}/vault-leases.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
results="$tmp/results"     # <prefix>\t<count>
failures="$tmp/failures"   # <prefix>\t<error>
mounts="$tmp/mounts"       # one mount path per line, with trailing /
: >"$results"; : >"$failures"; : >"$mounts"

# List keys under a lookup prefix as a JSON array.
# Vault's CLI exits 2 both for an empty listing and for real errors, so tell
# them apart by the "No value found" message. Real errors are recorded in
# $failures and the prefix is treated as empty for traversal purposes.
# Returns 1 on a real error.
list_keys() {
    local prefix="$1" out err rc
    out=$(vault list -format=json "sys/leases/lookup/$prefix" 2>"$tmp/err")
    rc=$?
    if (( rc == 0 )); then
        printf '%s\n' "$out"
        return 0
    fi
    err=$(tr -s '\n\t ' '   ' <"$tmp/err" | sed 's/ *$//')
    if [[ "$err" == *"No value found"* ]]; then
        echo '[]'
        return 0
    fi
    printf '%s\t%s\n' "${prefix:-/}" "$err" >>"$failures"
    echo '[]'
    return 1
}

# Recursively walk a prefix. Keys ending in "/" are sub-prefixes, everything
# else is a lease ID. Each prefix that directly holds leases is written to
# $results with its count.
walk() {
    local prefix="$1" keys count sub
    keys=$(list_keys "$prefix")
    count=$(jq '[.[] | select(endswith("/") | not)] | length' <<<"$keys")
    if (( count > 0 )); then
        printf '%s\t%d\n' "${prefix%/}" "$count" >>"$results"
    fi
    while IFS= read -r sub; do
        [[ -n "$sub" ]] && walk "${prefix}${sub}"
    done < <(jq -r '.[] | select(endswith("/"))' <<<"$keys")
}

# Root listing must succeed (an empty listing is fine). Anything else means
# we can't produce a meaningful report at all.
if ! list_keys "" >/dev/null; then
    echo "error: cannot list sys/leases/lookup:" >&2
    cut -f2- "$failures" >&2
    echo "Check VAULT_ADDR, VAULT_TOKEN, VAULT_NAMESPACE and that the token has 'list' on sys/leases/lookup/*." >&2
    exit 1
fi

# Mount paths, used to group lease prefixes by their real mount even when
# mounts are nested (e.g. team/dev/ and team/prod/). Needs read on sys/mounts
# and sys/auth; falls back to a first-segment heuristic if unavailable.
mount_source=exact
if secrets_json=$(vault secrets list -format=json 2>/dev/null) &&
   auth_json=$(vault auth list -format=json 2>/dev/null); then
    jq -r 'keys[]' <<<"$secrets_json" >>"$mounts"
    jq -r 'keys[] | "auth/" + .' <<<"$auth_json" >>"$mounts"
else
    mount_source=heuristic
fi

walk ""

echo "=== Vault Lease Report ==="
echo "Time: $(date)"
echo ""

if [[ "$mount_source" == heuristic ]]; then
    echo "WARNING: could not read mount tables (sys/mounts, sys/auth); grouping by"
    echo "         first path segment. Nested mounts may be merged in per-mount totals."
    echo ""
fi

# Group by mount (longest mount path that prefixes the lease path, else the
# heuristic) and print the tree. Mounts appear in first-seen order.
awk -F'\t' -v mounts_file="$mounts" '
    BEGIN {
        while ((getline m < mounts_file) > 0) if (m != "") mlist[++nm] = m
    }
    function mount_of(p,    i, best, n) {
        best = ""
        for (i = 1; i <= nm; i++)
            if (index(p "/", mlist[i]) == 1 && length(mlist[i]) > length(best))
                best = mlist[i]
        if (best != "") return substr(best, 1, length(best) - 1)
        n = split(p, seg, "/")
        return (seg[1] == "auth" && n > 1) ? seg[1] "/" seg[2] : seg[1]
    }
    {
        path = $1; count = $2 + 0
        m = mount_of(path)
        if (!(m in total)) order[++no] = m
        total[m] += count
        rows[m] = rows[m] sprintf("  ├─ %s: %d leases\n",
                  (path == m ? "(root)" : substr(path, length(m) + 2)), count)
        grand += count
    }
    END {
        if (no == 0) print "No active leases found.\n"
        for (i = 1; i <= no; i++) {
            m = order[i]
            printf "Mount: %s\n%s  └─ Total for %s: %d leases\n\n", m, rows[m], m, total[m]
        }
        print "=== Grand Total ==="
        printf "Total: %d leases\n", grand
    }
' "$results"

if [[ -s "$failures" ]]; then
    echo ""
    echo "WARNING: REPORT INCOMPLETE - $(wc -l <"$failures" | tr -d ' ') lease prefix(es) could not be listed."
    echo "Totals above exclude leases under these prefixes:"
    while IFS=$'\t' read -r prefix err; do
        echo "  - ${prefix}: ${err}"
    done <"$failures"
    exit 3
fi
