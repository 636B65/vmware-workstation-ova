#!/usr/bin/env bash
# Exercises the public export entry points with a synthetic inventory and stub OVF Tool.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

export VMWARE_INVENTORY="$tmp/inventory.vmls"
export OVFTOOL="$tmp/ovftool"
cat > "$OVFTOOL" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == --acceptAllEulas && -f "$2" ]]
: > "$3"
STUB
chmod +x "$OVFTOOL"
touch "$tmp/available.vmx"

mixed_inventory() {
  printf 'vmlist0.config = "%s/available.vmx"\nvmlist1.config = "%s/missing.vmx"\nvmlist2.config = "%s/missing.vmx"\nvmlist3.config = "Library Folder"\n' "$tmp" "$tmp" "$tmp" > "$VMWARE_INVENTORY"
}

check_export() {
  local shell=$1
  shift
  local -a entry=("$@")
  local output="$tmp/$shell-all"
  mixed_inventory

  if "${entry[@]}" -export -all -path "$output" > "$tmp/log" 2>&1; then
    cat "$tmp/log"
    echo "$shell reported success for an incomplete inventory" >&2
    return 1
  fi
  grep -Fq '1 VM(s) exported, 0 failed, 0 skipped, 1' "$tmp/log" || { cat "$tmp/log" >&2; return 1; }
  grep -Fq "missing from disk." "$tmp/log"
  [[ -f "$output/available.ova" ]]

  "${entry[@]}" -export -vm 1 -path "$tmp/$shell-selected"
  [[ -f "$tmp/$shell-selected/available.ova" ]]

  touch "$tmp/missing.vmx"
  "${entry[@]}" -export -all -path "$tmp/$shell-complete"
  [[ -f "$tmp/$shell-complete/available.ova" && -f "$tmp/$shell-complete/missing.ova" ]]
  rm -- "$tmp/missing.vmx"

  # |C3|85 is one UTF-8 character; "1 , 2" are two VMs and "1 2" is not number 12.
  touch "$tmp/two.vmx"
  printf 'vmlist0.config = "%s/available.vmx"\nvmlist0.DisplayName = "|C3|85ngstr\303\266m"\nvmlist1.config = "%s/two.vmx"\n' "$tmp" "$tmp" > "$VMWARE_INVENTORY"
  "${entry[@]}" -export -vm " 1 , 2 " -path "$tmp/$shell-utf8"
  [[ -f "$tmp/$shell-utf8/Ångström.ova" && -f "$tmp/$shell-utf8/two.ova" ]] || { ls "$tmp/$shell-utf8" >&2; return 1; }
  local i
  for i in {0..11}; do
    touch "$tmp/x$i.vmx"
    printf 'vmlist%s.config = "%s/x%s.vmx"\n' "$i" "$tmp" "$i"
  done > "$VMWARE_INVENTORY"
  if "${entry[@]}" -export -vm "1 2" -path "$tmp/$shell-space" > "$tmp/log" 2>&1; then
    echo "$shell exported VM 12 for the selection '1 2'" >&2
    return 1
  fi
}

# Workstation on Windows writes the inventory in the system's ANSI code page.
check_windows_encoding() {
  printf '.encoding = "windows-1252"\r\nvmlist0.config = "%s/available.vmx"\r\nvmlist0.DisplayName = "|C5ngstr\366m"\r\n' "$tmp" > "$VMWARE_INVENTORY"
  "$@" -export -all -path "$tmp/ansi"
  [[ -f "$tmp/ansi/Ångström.ova" ]] || { ls "$tmp/ansi" >&2; return 1; }
}

case "${1:-}" in
  bash) check_export bash bash "$root/vmware-ova.sh" ;;
  pwsh)
    check_export pwsh pwsh -NoLogo -NoProfile -File "$root/vmware-ova.ps1"
    check_windows_encoding pwsh -NoLogo -NoProfile -File "$root/vmware-ova.ps1"
    ;;
  *) echo "Usage: $0 bash|pwsh" >&2; exit 2 ;;
esac
