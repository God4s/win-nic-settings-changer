#!/usr/bin/env bash

section() {
  printf '\n=== %s ===\n' "$1"
}

has() {
  command -v "$1" >/dev/null 2>&1
}

section "Sistema"
. /etc/os-release
printf '%-14s %s\n' "Kompiuteris:" "$(hostname)"
printf '%-14s %s\n' "Vartotojas:" "$(whoami)"
printf '%-14s %s\n' "OS:" "$PRETTY_NAME"
printf '%-14s %s\n' "Branduolys:" "$(uname -r)"
printf '%-14s %s\n' "Data:" "$(date '+%F %T')"

section "Sąsajos"
printf '%-16s %-8s %-19s %-6s %s\n' "SASAJA" "BUSENA" "MAC" "MTU" "GREITIS"
for path in /sys/class/net/*/; do
  dev=$(basename "$path")
  state=$(cat "$path/operstate" 2>/dev/null)
  mac=$(cat "$path/address" 2>/dev/null)
  mtu=$(cat "$path/mtu" 2>/dev/null)
  speed=$(cat "$path/speed" 2>/dev/null)
  [ -n "$speed" ] && [ "$speed" -gt 0 ] 2>/dev/null && speed="${speed} Mb/s" || speed="-"
  printf '%-16s %-8s %-19s %-6s %s\n' "$dev" "$state" "$mac" "$mtu" "$speed"
done

section "IPv4 adresai"
ip -4 -br addr

section "IPv6 adresai"
ip -6 -br addr

section "Maršrutai"
ip route
gateway=$(ip route show default | awk '{print $3; exit}')
printf 'Numatytasis šliuzas: %s\n' "${gateway:--}"

section "DNS"
if has resolvectl && resolvectl status >/dev/null 2>&1; then
  resolvectl dns
else
  grep -E '^(nameserver|search|domain)' /etc/resolv.conf
fi

section "/etc/hosts"
grep -vE '^\s*(#|$)' /etc/hosts

if has nmcli && nmcli -t general status >/dev/null 2>&1; then
  section "NetworkManager"
  nmcli device status
fi

section "Kaimynai (ARP)"
ip neigh

section "Klausomi prievadai"
if has ss; then
  ss -tuln
else
  echo "ss nerasta (įdiekite iproute arba iproute2)"
fi
