#!/bin/bash
set -euo pipefail

SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
TARGET_SCRIPT="$CLAUDE_DIR/statusline.sh"
TARGET_SETTINGS="$CLAUDE_DIR/settings.json"

command -v jq > /dev/null || { echo "jq is required but not installed." >&2; exit 1; }

current='{}'
if [ -s "$TARGET_SETTINGS" ]; then
    current=$(jq -e 'select(type == "object")' "$TARGET_SETTINGS" 2> /dev/null) || {
        echo "$TARGET_SETTINGS is not a valid JSON object. Fix it and run again." >&2
        exit 1
    }
fi

mkdir -p "$CLAUDE_DIR"

if [ -e "$TARGET_SCRIPT" ] && ! cmp -s "$SOURCE_DIR/statusline.sh" "$TARGET_SCRIPT"; then
    read -r -p "$TARGET_SCRIPT exists and differs. Overwrite? [y/N] " answer
    case "$answer" in
        [yY] | [yY][eE][sS]) ;;
        *) echo "Aborted."; exit 1 ;;
    esac
fi

install -m 755 "$SOURCE_DIR/statusline.sh" "$TARGET_SCRIPT"
echo "Installed $TARGET_SCRIPT."

changes=$(jq -cn --argjson cur "$current" --slurpfile new "$SOURCE_DIR/settings.json" '
    def diff($a; $b; $p):
        if ($a | type) == "object" and ($b | type) == "object" then
            ($b | keys_unsorted[]) as $k
            | if $a | has($k) then diff($a[$k]; $b[$k]; $p + [$k])
              else {kind: "add", path: ($p + [$k]), theirs: $b[$k]} end
        elif $a == $b then empty
        else {kind: "conflict", path: $p, ours: $a, theirs: $b} end;
    [diff($cur; $new[0]; [])]')
adds=$(jq -c 'map(select(.kind == "add"))' <<< "$changes")
conflicts=$(jq -c 'map(select(.kind == "conflict"))' <<< "$changes")

labels=()
ours=()
theirs=()
selected=()
while IFS= read -r label && IFS= read -r our && IFS= read -r their; do
    labels+=("$label")
    ours+=("$our")
    theirs+=("$their")
    selected+=(1)
done < <(jq -r '.[] | (.path | map(tostring) | join(".")), (.ours | tojson), (.theirs | tojson)' <<< "$conflicts")

fit() {
    local text=$1 width=$2
    if [ "${#text}" -gt "$width" ]; then
        text="${text:0:$((width - 3))}..."
    fi
    printf '%s' "$text"
}

draw_picker() {
    local cols rows visible end i pointer mark
    cols=$(tput cols 2> /dev/null || echo 80)
    rows=$(tput lines 2> /dev/null || echo 24)
    visible=$(((rows - 4) / 3))
    if [ "$visible" -lt 1 ]; then visible=1; fi
    if [ "$cursor" -lt "$top" ]; then top=$cursor; fi
    if [ "$cursor" -ge $((top + visible)) ]; then top=$((cursor - visible + 1)); fi
    end=$((top + visible))
    if [ "$end" -gt "$count" ]; then end=$count; fi

    printf '\033[H'
    printf '%s\033[K\n' "$(fit "Conflicting settings: [x] = use repo value, [ ] = keep yours" $((cols - 1)))"
    printf '%s\033[K\n' "$(fit "Up/Down or j/k: move  Space: toggle  a: toggle all  Enter: apply  q: quit" $((cols - 1)))"
    printf '\033[K\n'
    for ((i = top; i < end; i++)); do
        pointer=' '
        if [ "$i" -eq "$cursor" ]; then pointer='>'; fi
        mark=' '
        if [ "${selected[i]}" -eq 1 ]; then mark='x'; fi
        printf '%s [%s] %s\033[K\n' "$pointer" "$mark" "$(fit "${labels[i]}" $((cols - 7)))"
        printf '        yours: %s\033[K\n' "$(fit "${ours[i]}" $((cols - 16)))"
        printf '        repo:  %s\033[K\n' "$(fit "${theirs[i]}" $((cols - 16)))"
    done
    if [ "$count" -gt "$visible" ]; then
        printf '  (%d-%d of %d)\033[K\n' $((top + 1)) "$end" "$count"
    fi
    printf '\033[J'
}

pick_conflicts() {
    local key count=${#labels[@]} cursor=0 top=0 value i
    tput smcup 2> /dev/null || true
    tput civis 2> /dev/null || true
    trap 'tput cnorm > /dev/tty 2> /dev/null; tput rmcup > /dev/tty 2> /dev/null' EXIT
    trap 'exit 130' INT
    while true; do
        draw_picker
        IFS= read -rsn1 key || { key=q; }
        case "$key" in
            $'\033')
                IFS= read -rsn2 -t 1 key || key=''
                case "$key" in
                    '[A' | 'OA') cursor=$(((cursor - 1 + count) % count)) ;;
                    '[B' | 'OB') cursor=$(((cursor + 1) % count)) ;;
                esac
                ;;
            k) cursor=$(((cursor - 1 + count) % count)) ;;
            j) cursor=$(((cursor + 1) % count)) ;;
            ' ') selected[cursor]=$((1 - selected[cursor])) ;;
            a)
                value=0
                for ((i = 0; i < count; i++)); do
                    if [ "${selected[i]}" -eq 0 ]; then value=1; fi
                done
                for ((i = 0; i < count; i++)); do selected[i]=$value; done
                ;;
            q | Q) break ;;
            '') break ;;
        esac
    done
    tput cnorm 2> /dev/null || true
    tput rmcup 2> /dev/null || true
    trap - EXIT INT
    [ "$key" != q ] && [ "$key" != Q ]
}

interactive=true
if [ "${#labels[@]}" -gt 0 ]; then
    if (: < /dev/tty) 2> /dev/null; then
        pick_conflicts < /dev/tty > /dev/tty || { echo "Aborted. $TARGET_SETTINGS was not changed."; exit 1; }
    else
        interactive=false
        for ((i = 0; i < ${#selected[@]}; i++)); do selected[i]=0; done
    fi
fi

selection='[]'
if [ "${#selected[@]}" -gt 0 ]; then
    selection=$(printf '%s\n' "${selected[@]}" | jq -cs .)
fi
decided=$(jq -cn --argjson conflicts "$conflicts" --argjson sel "$selection" \
    '$conflicts | to_entries | map(.value + {use_repo: ($sel[.key] == 1)})')
apply=$(jq -cn --argjson adds "$adds" --argjson decided "$decided" '$adds + ($decided | map(select(.use_repo)))')

if [ "$(jq length <<< "$apply")" -eq 0 ]; then
    echo "No changes to $TARGET_SETTINGS."
else
    result=$(jq -n --argjson cur "$current" --argjson apply "$apply" \
        'reduce $apply[] as $c ($cur; setpath($c.path; $c.theirs))')
    if [ -e "$TARGET_SETTINGS" ]; then
        backup="$TARGET_SETTINGS.bak.$(date +%Y%m%d-%H%M%S)"
        cp -p "$TARGET_SETTINGS" "$backup"
        echo "Backed up $TARGET_SETTINGS to $backup."
    fi
    printf '%s\n' "$result" > "$TARGET_SETTINGS"
    echo "Updated $TARGET_SETTINGS."
fi

jq -rn --argjson adds "$adds" --argjson decided "$decided" '
    def name: .path | map(tostring) | join(".");
    ($adds | map("  + \(name)")) as $added
    | ($decided | map(select(.use_repo) | "  ~ \(name): \(.ours | tojson) -> \(.theirs | tojson)")) as $replaced
    | ($decided | map(select(.use_repo | not) | "  = \(name): \(.ours | tojson) (repo: \(.theirs | tojson))")) as $kept
    | (if ($added | length) > 0 then "Added:", $added[] else empty end),
      (if ($replaced | length) > 0 then "Replaced:", $replaced[] else empty end),
      (if ($kept | length) > 0 then "Kept yours:", $kept[] else empty end)'

if [ "$interactive" = false ]; then
    echo "No terminal was found, so your values were kept for every conflict. To choose, run ./install.sh in a terminal."
fi

echo "Restart Claude Code to see the changes."
