#!/usr/bin/env bash
# Add or update a NeoForge/Forge mod in a Fabric packwiz pack, keeping the "-forge" file naming.
#
# Usage (run from the pack folder, the one with pack.toml):
#   forge-mod-update.sh <modrinth download link>          # the CDN link of the Download button
#   forge-mod-update.sh <project-id> <version-id>
#   forge-mod-update.sh <link> <link> ...                 # several mods at once (links only)
#
# For each mod it runs `packwiz modrinth add --project-id X --version-id Y`, replaces the
# existing mods/<slug>-forge.pw.toml with the new file (or creates it on a first add),
# pins it so `packwiz update --all` can't swap it for a Fabric build, and refreshes the index.
# packwiz's own output is shown as-is. The old file is only removed after packwiz succeeds.
# In zsh, quote links that contain "?" (or use: alias fmu='noglob ./forge-mod-update.sh').

set -u
PACKWIZ=${PACKWIZ:-./packwiz}
[ -f pack.toml ] || { echo "No pack.toml here. Run this from the pack folder."; exit 1; }
[ -x "$PACKWIZ" ] || PACKWIZ=$(command -v packwiz) || { echo "packwiz not found (set PACKWIZ=/path/to/packwiz)"; exit 1; }
[ $# -ge 1 ] || { sed -n '2,11p' "$0"; exit 1; }

update_one() {
    local pid=$1 vid=$2 all f old="" new="" target
    echo "== project $pid, version $vid"

    "$PACKWIZ" modrinth add --project-id "$pid" --version-id "$vid" \
        || { echo "!! packwiz failed, nothing was renamed or removed"; return 1; }

    all=$(grep -l "mod-id = \"$pid\"" mods/*.pw.toml 2>/dev/null)
    for f in $all; do
        case $f in
            *-forge.pw.toml) old=$f ;;
            *)               new=$f ;;
        esac
    done

    if [ -n "$new" ]; then
        target=${old:-${new%.pw.toml}-forge.pw.toml}
        [ -n "$old" ] && rm -- "$old"
        mv -- "$new" "$target"
    elif [ -n "$old" ]; then
        target=$old                       # packwiz updated the existing file in place
    else
        echo "!! couldn't find a .pw.toml with mod-id $pid after the add"; return 1
    fi

    grep -q "version = \"$vid\"" "$target" \
        || echo "!! warning: $target doesn't contain version $vid, check it"

    "$PACKWIZ" pin "$(basename "$target" .pw.toml)" || echo "!! pin failed for $target"
    "$PACKWIZ" refresh || return 1

    echo "-> $target"
    grep -E '^(name|filename) ' "$target" | sed 's/^/   /'
}

parse_link() {
    printf '%s\n' "$1" | sed -nE 's#.*cdn\.modrinth\.com/data/([A-Za-z0-9]+)/versions/([A-Za-z0-9]+)/.*#\1 \2#p'
}

rc=0
case ${1:-} in http*) is_link=1 ;; *) is_link=0 ;; esac
if [ $# -eq 2 ] && [ "$is_link" -eq 0 ]; then
    update_one "$1" "$2" || rc=1
else
    for link in "$@"; do
        ids=$(parse_link "$link")
        if [ -z "$ids" ]; then
            echo "!! not a Modrinth CDN download link: $link"; rc=1; continue
        fi
        # shellcheck disable=SC2086
        update_one $ids || rc=1
    done
fi
exit $rc
