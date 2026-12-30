#!/usr/bin/env bash
# Add or update a NeoForge/Forge mod in a Fabric packwiz pack, keeping the "-forge" file naming.
# Works with Modrinth and CurseForge. Run it from the pack folder (the one with pack.toml).
#
#   forge-mod-update.sh '<link>' ['<link>' ...]
#   forge-mod-update.sh <project-id> <version-id>      # Modrinth IDs (letters+digits)
#   forge-mod-update.sh <addon-id> <file-id>           # CurseForge IDs (digits only)
#
# Links it understands:
#   Modrinth   https://cdn.modrinth.com/data/<project>/versions/<version>/<file>.jar   (Download button)
#   CurseForge https://www.curseforge.com/api/v1/mods/<addon>/files/<file>/download    (Download button)
#   CurseForge https://www.curseforge.com/minecraft/mc-mods/<slug>/files/<file>        (file page)
#
# For each mod it runs the matching `packwiz ... add`, replaces the existing
# mods/<slug>-forge.pw.toml with the new file (or creates it on a first add), pins it so
# `packwiz update --all` can't swap it for a Fabric build, and refreshes the index.
# packwiz's own output is shown as-is. The old file is only removed after packwiz succeeds.
# In zsh, quote links containing "?" (or: alias fmu='noglob ./forge-mod-update.sh').

set -u
PACKWIZ=${PACKWIZ:-./packwiz}
[ -f pack.toml ] || { echo "No pack.toml here. Run this from the pack folder."; exit 1; }
[ -x "$PACKWIZ" ] || PACKWIZ=$(command -v packwiz) || { echo "packwiz not found (set PACKWIZ=/path/to/packwiz)"; exit 1; }
[ $# -ge 1 ] || { sed -n '2,19p' "$0"; exit 1; }

# update_one KIND A B [URL]   KIND: mr (A=project id, B=version id) or cf (A=addon id or -, B=file id)
update_one() {
    kind=$1; a=$2; b=$3; url=${4:-}
    echo "== $kind: $a $b"

    case $kind in
        mr) marker="version = \"$b\""
            "$PACKWIZ" modrinth add --project-id "$a" --version-id "$b" ;;
        cf) marker="file-id = $b"
            if [ -n "$url" ]; then
                "$PACKWIZ" curseforge add "$url"
            else
                "$PACKWIZ" curseforge add --addon-id "$a" --file-id "$b"
            fi ;;
        *)  echo "!! internal error: unknown kind $kind"; return 1 ;;
    esac || { echo "!! packwiz failed, nothing was renamed or removed"; return 1; }

    # The file packwiz just wrote is the one that contains this exact version/file ID.
    new=$(grep -lx -- "$marker" mods/*.pw.toml 2>/dev/null | head -n 1)
    [ -n "$new" ] || { echo "!! couldn't find a .pw.toml containing '$marker' after the add"; return 1; }

    # The project ID read back from the new file, so every add path works the same way.
    if [ "$kind" = mr ]; then
        pid=$(sed -nE 's/^mod-id = "(.*)"$/\1/p' "$new" | head -n 1)
        pidline="mod-id = \"$pid\""
    else
        pid=$(sed -nE 's/^project-id = ([0-9]+)$/\1/p' "$new" | head -n 1)
        pidline="project-id = $pid"
    fi
    [ -n "$pid" ] || { echo "!! couldn't read the project id from $new"; return 1; }

    old=""
    for f in $(grep -lx -- "$pidline" mods/*.pw.toml 2>/dev/null); do
        [ "$f" = "$new" ] && continue
        case $f in *-forge.pw.toml) old=$f ;; esac
    done

    case $new in
        *-forge.pw.toml)                  # packwiz updated the existing file in place
            target=$new ;;
        *)
            target=${old:-${new%.pw.toml}-forge.pw.toml}
            [ -n "$old" ] && rm -- "$old"
            mv -- "$new" "$target" ;;
    esac

    "$PACKWIZ" pin "$(basename "$target" .pw.toml)" || echo "!! pin failed for $target"
    "$PACKWIZ" refresh || return 1

    echo "-> $target"
    grep -E '^(name|filename) ' "$target" | sed 's/^/   /'
}

# parse_link URL -> prints "kind a b [url]" or nothing
parse_link() {
    case $1 in
        *cdn.modrinth.com/data/*/versions/*)
            ids=$(printf '%s\n' "$1" | sed -nE 's#.*cdn\.modrinth\.com/data/([A-Za-z0-9]+)/versions/([A-Za-z0-9]+)/.*#\1 \2#p')
            [ -n "$ids" ] && echo "mr $ids" ;;
        *curseforge.com/api/v1/mods/*/files/*)
            ids=$(printf '%s\n' "$1" | sed -nE 's#.*curseforge\.com/api/v1/mods/([0-9]+)/files/([0-9]+).*#\1 \2#p')
            [ -n "$ids" ] && echo "cf $ids" ;;
        *curseforge.com/*/files/*)
            fid=$(printf '%s\n' "$1" | sed -nE 's#.*curseforge\.com/.*/files/([0-9]+).*#\1#p')
            [ -n "$fid" ] && echo "cf - $fid ${1%%\?*}" ;;
    esac
}

rc=0
case ${1:-} in http*) is_link=1 ;; *) is_link=0 ;; esac
if [ $# -eq 2 ] && [ "$is_link" -eq 0 ]; then
    case "$1$2" in
        *[!0-9]*) update_one mr "$1" "$2" || rc=1 ;;
        *)        update_one cf "$1" "$2" || rc=1 ;;
    esac
else
    for link in "$@"; do
        parsed=$(parse_link "$link")
        if [ -z "$parsed" ]; then
            echo "!! not a recognised Modrinth/CurseForge download link: $link"; rc=1; continue
        fi
        read -r kind a b url <<PARSED
$parsed
PARSED
        update_one "$kind" "$a" "$b" "${url:-}" || rc=1
    done
fi
exit $rc
