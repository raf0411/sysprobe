#!/usr/bin/env bash

for cmd in grep awk sort uniq; do
     if ! command -v "$cmd" > /dev/null ; then
        printf 'missing required command: %s\n' "$cmd" >&2
        exit 3
     fi
done

if [ -z "$1" ]; then
    printf 'no argument!\n' >&2
    exit 2
fi

if ! [ -f "$1" ] || ! [ -r "$1" ]; then
    printf 'argument is not a readable file\n' >&2
    exit 2
fi

errors=$(grep -c 'ERROR' "$1")
auth_errors=$(grep "login failed for user" "$1" | awk '{print $NF}' | sort | uniq -c | sort -nr)
memory=""
hostname=""
load=""
disk=""
procs=""
journal_lines=""
gateway_line=""
address_line=""
listening_line=""

if command -v hostname > /dev/null; then
    hostname=$(hostname)
else
    hostname="unavailable"
fi

if command -v uptime > /dev/null && command -v sed > /dev/null; then
    load=$(uptime | sed 's/.*load average: //')
else
    load="unavailable"
fi

if command -v df > /dev/null; then
    disk=$(df -h / | awk '{print $3, "of " $2, "(" $5 ")"}' | tail -n 1)
else
    disk="unavailable"
fi

if command -v free > /dev/null; then
    memory=$(free -h | awk '/^Mem:/ {print $7 " available of " $2}')
else
    memory="unavailable"
fi

if command -v ps > /dev/null; then
   procs=$(ps -eo pid,comm,%cpu --sort=-%cpu | head -n 4)
else
   procs="unavailable"
fi

service="$2"
if [ -z "$service" ]; then
    service_line="Service: not requested"
elif ! command -v systemctl > /dev/null; then
    service_line="Service: unavailable"
else
    state=$(systemctl is-active "$service")
    svc_status=$?
    if [ "$svc_status" -eq 4 ]; then
        service_line="Service: $service not found"
    else
        service_line="Service: $service $state"
        if command -v journalctl > /dev/null; then
            journal_lines=$(journalctl -u "$service" -n 3 --no-pager)
        else
            journal_lines="unavailable"
        fi
    fi
fi

report_dir="${SYSPROBE_REPORT_DIR:-reports}"
mkdir -p "$report_dir"
report_file="$report_dir/sysprobe-$(date +%Y-%m-%d_%H%M%S).txt"

{
printf '== System ==\n'
printf 'Host: %s\n' "$hostname"
printf 'Load: %s\n' "$load"
printf 'Disk /: %s\n' "$disk"
printf 'Memory: %s\n' "$memory"
printf 'Top processes (CPU):\n%s\n' "$procs"

printf 'OK: analyzing %s\n' "$1"
printf '== Log summary ==\n'
printf 'ERROR lines: %s\n' "$errors"
printf 'Failed logins:\n'
printf '%s\n' "$auth_errors"

printf '== Service ==\n'
printf '%s\n' "$service_line"

if [ -n "$journal_lines" ]; then printf 'Recent journal:\n%s\n' "$journal_lines"; fi

if command -v ip > /dev/null; then
    gateway_line=$(ip route get 1.1.1.1 2>/dev/null | awk 'NR==1{print $3 " via " $5}')
    iface=$(printf '%s\n' "$gateway_line" | awk '{print $3}')
    if [[ -z "$iface"  ]]; then
          gateway_line="none (no default route)"
          address_line="none"
    else
          address_line=$(ip -brief -4 address show dev "$iface" | awk '{print $3}')
    fi
else
    gateway_line="unavailable"
    address_line="unavailable"
fi

if command -v ss > /dev/null; then
	listening_line=$(ss -Htln | awk '{print $4}' | paste -sd ' ')
	if [ -z "$listening_line"  ]; then
		listening_line="none"
	fi
else
	listening_line="unavailable"
fi

printf '== Network ==\n'
printf 'Gateway: %s\n' "$gateway_line"
printf 'Address: %s\n' "$address_line"
printf 'Listening: %s\n' "$listening_line"

} | tee "$report_file";

statuses=("${PIPESTATUS[@]}")
if [ "${statuses[1]}" -ne 0 ]; then
    printf 'could not save report: %s\n' "$report_file" >&2
    exit 4
fi

exit "${statuses[0]}"
