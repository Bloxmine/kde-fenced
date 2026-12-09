#!/bin/bash
# Helper for the Desktop Fence plasmoid. All file operations happen here so the
# QML side only has to build one shell command per action.
#
#   fence.sh list     FENCE_DIR LOCALE         -> one TAB-separated line per item:
#                                                 fileName name icon fallbackIcon isDir mtime mime linkTarget
#   fence.sh add      FENCE_DIR DESKTOP SRC... -> move SRC into the fence when it lives on
#                                                 the desktop or in another fence, otherwise
#                                                 create a symlink (a "shortcut") to it;
#                                                 prints the new file names
#   fence.sh release  FENCE_DIR DESKTOP NAME...-> move items back onto the desktop
#   fence.sh releaseall FENCE_DIR DESKTOP      -> every tab's items back to the desktop
#   fence.sh trash    PATH...
#   fence.sh open     PATH...
#   fence.sh properties URL...                 -> file manager's Properties dialog
#   fence.sh showitem URL                      -> open the folder containing URL, item selected
#   fence.sh blurconfig                        -> the KWin blur effect and its settings
#
# Tabs: a fence's own folder is its first tab ("main"). Further tabs are folders in
# FENCE_DIR/.tabs/<id>; FENCE_DIR/.fence-tabs lists "id<TAB>title" in display order.
#   fence.sh tabs      FENCE_DIR                   -> "id<TAB>title" lines (none: single tab)
#   fence.sh tabadd    FENCE_DIR MAIN_TITLE TITLE  -> prints the new tab's id
#   fence.sh tabrename FENCE_DIR ID TITLE
#   fence.sh tabmove   FENCE_DIR ID DELTA          -> move a tab left (-1) or right (+1)
#   fence.sh tabremove FENCE_DIR ID DESKTOP        -> its items go back to the desktop

set -u
cmd=${1:-}; shift || true

# Print a path in DIR for NAME that does not exist yet: "name (2).ext", ...
unique_dest() {
    local dir=$1 name=$2 base ext n=1 cand
    cand="$dir/$name"
    if [[ ! -e $cand && ! -L $cand ]]; then printf '%s' "$cand"; return; fi
    if [[ $name == *.* && $name != .* ]]; then base=${name%.*}; ext=.${name##*.}; else base=$name; ext=; fi
    while :; do
        n=$((n + 1)); cand="$dir/$base ($n)$ext"
        [[ -e $cand || -L $cand ]] || break
    done
    printf '%s' "$cand"
}

# Find the .desktop file for an "applications:foo.desktop" URL (e.g. from the launcher).
resolve_app() {
    local id=${1#applications:} d
    id=${id#/}
    local IFS=:
    for d in "${XDG_DATA_HOME:-$HOME/.local/share}" ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do
        [[ -f $d/applications/$id ]] && { printf '%s' "$d/applications/$id"; return; }
    done
}

desktop_entry() { # FILE LOCALE -> "name<TAB>icon"
    awk -v loc="$2" -v lang="${2%%_*}" '
        /^[ \t]*\[/ { ing = ($0 ~ /^\[Desktop Entry\][ \t]*$/); next }
        !ing || /^[ \t]*#/ || index($0, "=") == 0 { next }
        {
            key = substr($0, 1, index($0, "=") - 1); val = substr($0, index($0, "=") + 1)
            sub(/[ \t]+$/, "", key); sub(/^[ \t]+/, "", val)
            if (key == "Name[" loc "]") nloc = val
            else if (key == "Name[" lang "]") nlang = val
            else if (key == "Name") n = val
            else if (key == "Icon") ic = val
        }
        END { name = nloc != "" ? nloc : (nlang != "" ? nlang : n); printf "%s\t%s", name, ic }
    ' "$1"
}

case $cmd in
list)
    dir=$1; loc=${2:-C}
    mkdir -p -- "$dir"
    shopt -s nullglob
    for f in "$dir"/*; do
        fn=${f##*/}
        [[ $fn == *$'\n'* || $fn == *$'\t'* ]] && continue
        name=$fn icon= fallback=unknown isdir=0 mime= target=
        [[ -L $f ]] && target=$(readlink -f -- "$f")
        mtime=$(stat -L -c %Y -- "$f" 2>/dev/null || stat -c %Y -- "$f")
        if [[ -d $f ]]; then
            isdir=1 icon=folder fallback=folder mime=inode/directory
            if [[ -f $f/.directory ]]; then
                i=$(sed -n 's/^Icon=//p' "$f/.directory" | head -n1)
                [[ -n $i ]] && icon=$i
            fi
        elif [[ $fn == *.desktop ]]; then
            IFS=$'\t' read -r n i < <(desktop_entry "$f" "$loc")
            name=${n:-${fn%.desktop}}
            icon=${i:-application-x-executable}
            fallback=application-x-executable
            mime=application/x-desktop
        else
            mime=$(file --mime-type -b -L -- "$f" 2>/dev/null)
            icon=${mime/\//-}
            fallback=${mime%%/*}-x-generic
        fi
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$fn" "$name" "$icon" "$fallback" "$isdir" "$mtime" "$mime" "$target"
    done
    ;;
add)
    dir=$1 desktop=$2; shift 2
    mkdir -p -- "$dir"
    for src in "$@"; do
        [[ $src == applications:* ]] && src=$(resolve_app "$src")
        [[ -n $src && ( -e $src || -L $src ) ]] || continue
        src=${src%/}
        parent=${src%/*}
        [[ $parent == "$dir" ]] && continue                  # already in this fence
        [[ $src == "$desktop/.fences" || $dir == "$src"/* ]] && continue
        dest=$(unique_dest "$dir" "${src##*/}")
        if [[ $parent == "$desktop" || $parent == "$desktop/.fences/"* ]]; then
            mv -- "$src" "$dest"
        else
            ln -s -- "$src" "$dest"
        fi
        printf '%s\n' "${dest##*/}"
    done
    ;;
release)
    dir=$1 desktop=$2; shift 2
    for name in "$@"; do
        [[ -e $dir/$name || -L $dir/$name ]] || continue
        mv -- "$dir/$name" "$(unique_dest "$desktop" "$name")"
    done
    ;;
releaseall)
    dir=$1 desktop=$2
    shopt -s nullglob
    for d in "$dir" "$dir"/.tabs/*/; do
        d=${d%/}
        for f in "$d"/*; do
            mv -- "$f" "$(unique_dest "$desktop" "${f##*/}")"
        done
    done
    rm -f -- "$dir/.fence-tabs"
    rmdir -- "$dir"/.tabs/*/ "$dir/.tabs" "$dir" 2>/dev/null
    ;;
tabs)
    base=$1 f=$1/.fence-tabs
    [[ -f $f ]] || exit 0
    listed=" "
    while IFS=$'\t' read -r id title; do
        [[ -n $id && ( $id == main || -d $base/.tabs/$id ) ]] || continue
        printf '%s\t%s\n' "$id" "${title:-$id}"
        listed+="$id "
    done < "$f"
    # tab folders missing from the list (say, after editing it by hand) still show up
    shopt -s nullglob
    for d in "$base"/.tabs/*/; do
        id=${d%/}; id=${id##*/}
        [[ $listed == *" $id "* ]] || printf '%s\t%s\n' "$id" "$id"
    done
    ;;
tabadd)
    base=$1 f=$1/.fence-tabs
    mkdir -p -- "$base/.tabs"
    [[ -f $f ]] || printf 'main\t%s\n' "$2" > "$f"
    n=2
    while [[ -e $base/.tabs/t$n ]] || grep -q "^t$n"$'\t' "$f"; do n=$((n + 1)); done
    mkdir -- "$base/.tabs/t$n"
    printf 't%s\t%s\n' "$n" "$3" >> "$f"
    echo "t$n"
    ;;
tabrename)
    f=$1/.fence-tabs
    [[ -f $f ]] || exit 0
    ID=$2 TITLE=$3 awk 'BEGIN { FS = OFS = "\t" } $1 == ENVIRON["ID"] { $2 = ENVIRON["TITLE"] } { print }' "$f" > "$f.tmp" &&
        mv -- "$f.tmp" "$f"
    ;;
tabmove)
    f=$1/.fence-tabs
    [[ -f $f ]] || exit 0
    ID=$2 D=$3 awk '
        { line[NR] = $0; split($0, a, "\t"); if (a[1] == ENVIRON["ID"]) at = NR }
        END {
            to = at + ENVIRON["D"]
            if (at && to >= 1 && to <= NR) { t = line[at]; line[at] = line[to]; line[to] = t }
            for (i = 1; i <= NR; i++) print line[i]
        }' "$f" > "$f.tmp" && mv -- "$f.tmp" "$f"
    ;;
tabremove)
    base=$1 id=$2 desktop=$3 f=$1/.fence-tabs
    [[ -f $f ]] || exit 0
    d=$base; [[ $id == main ]] || d=$base/.tabs/$id
    shopt -s nullglob
    for item in "$d"/*; do
        mv -- "$item" "$(unique_dest "$desktop" "${item##*/}")"
    done
    [[ $id == main ]] || rmdir -- "$d" 2>/dev/null
    ID=$id awk 'BEGIN { FS = "\t" } $1 != ENVIRON["ID"]' "$f" > "$f.tmp" && mv -- "$f.tmp" "$f"
    ;;
trash)
    gio trash -- "$@"
    ;;
open)
    for p in "$@"; do setsid -f kioclient exec "$p" >/dev/null 2>&1; done
    ;;
properties|showitem)
    method=ShowItemProperties; [[ $cmd == showitem ]] && method=ShowItems
    urls=$(IFS=,; printf '%s' "$*")   # URLs are percent-encoded, so they contain no commas
    dbus-send --session --type=method_call --dest=org.freedesktop.FileManager1 \
        /org/freedesktop/FileManager1 "org.freedesktop.FileManager1.$method" \
        "array:string:$urls" "string:"
    ;;
blurconfig)
    # Which KWin blur effect is active and its settings, as one TAB-separated line:
    #   effect strength(1-15) noise(0-255) brightness% saturation% contrast%
    # effect is better-blur-dx, blur or none. Defaults follow each effect's kcfg.
    awk -F= '
        /^\[/ { grp = $0; next }
        index($0, "=") == 0 { next }
        {
            key = $1; val = substr($0, index($0, "=") + 1)
            if (grp == "[Plugins]") plug[key] = val
            else if (grp == "[Effect-better-blur-dx]") dx[key] = val
            else if (grp == "[Effect-blur]") kb[key] = val
        }
        function get(arr, k, d) { return (k in arr) && arr[k] != "" ? arr[k] : d }
        END {
            if (plug["better_blur_dxEnabled"] == "true")
                printf "better-blur-dx\t%s\t%s\t%s\t%s\t%s\n", get(dx, "BlurStrength", 15), get(dx, "NoiseStrength", 5),
                       get(dx, "Brightness", 100), get(dx, "Saturation", 150), get(dx, "Contrast", 100)
            else if (plug["blurEnabled"] != "false")
                printf "blur\t%s\t%s\t100\t100\t100\n", get(kb, "BlurStrength", 15), get(kb, "NoiseStrength", 5)
            else
                printf "none\t0\t0\t100\t100\t100\n"
        }
    ' "${XDG_CONFIG_HOME:-$HOME/.config}/kwinrc" 2>/dev/null || printf 'none\t0\t0\t100\t100\t100\n'
    ;;
*)
    echo "unknown command: $cmd" >&2; exit 2
    ;;
esac
