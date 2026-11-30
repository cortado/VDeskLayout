#!/bin/zsh
# Snapshot and restore window placement by stable Space ID (not desktop number, which changes
# when macOS rearranges Spaces).
#   scripts/restore-baseline.sh save <file>      record "<bundleID> <windowID> <number> <spaceID>"
#   scripts/restore-baseline.sh restore <file>   put each window back on its recorded Space
cd "${0:A:h}/.."
V=.build/debug/vdesk
case $1 in
save)
  for b in $($V snapshot | grep -o '\[[^]]*\]' | tr -d '[]' | sort -u); do $V windows $b | sed "s/^/$b /"; done > "$2"
  echo "saved $(wc -l < "$2" | tr -d ' ') windows to $2" ;;
restore)
  typeset -A number_of
  while read -r sid num; do number_of[$sid]=$num; done < <($V spaces)
  moved=0; failed=0; gone=0
  while read -r bundle id _ sid; do
    target=${number_of[$sid]}
    if [[ -z $target ]]; then echo "space $sid is gone: $bundle $id"; gone=$((gone+1)); continue; fi
    current=$($V windows $bundle </dev/null | awk -v id=$id '$1==id{print $3}')
    [[ -z $current || $current == $sid ]] && continue
    if $V move --window $id $target </dev/null >/dev/null 2>&1; then moved=$((moved+1)); else failed=$((failed+1)); echo "failed: $bundle $id"; fi
  done < "$2"
  echo "restored: $moved moved, $failed failed, $gone on removed desktops" ;;
*) echo "usage: $0 save|restore <file>"; exit 1 ;;
esac
