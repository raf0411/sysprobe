#! /usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1

failed=0

export SYSPROBE_REPORT_DIR="$(mktemp -d)"

bin/sysprobe.sh samples/good.log >/dev/null 2>/dev/null
status="$?"
if [ "$status" -eq 0 ]; then
    echo "PASS valid file"
else
    echo "FAIL valid file (expected 0, got $status)"
    failed=1
fi

bin/sysprobe.sh >/dev/null 2>/dev/null
status="$?"
if [ "$status" -eq 2 ]; then
    echo "PASS missing arguments"
else
    echo "FAIL missing arguments (expected 2, got $status)"
    failed=1
fi

bin/sysprobe.sh missing.log >/dev/null 2>/dev/null
status="$?"
if [ "$status" -eq 2 ]; then
    echo "PASS missing file"
else
    echo "FAIL missing file (expected 2, got $status)"
    failed=1
fi

bin/sysprobe.sh reports/ >/dev/null 2>/dev/null
status="$?"
if [ "$status" -eq 2 ]; then
    echo "PASS directory argument"
else
    echo "FAIL directory argument (expected 2, got $status)"
    failed=1
fi

bin/sysprobe.sh samples/auth-mixed.log | grep -q "7f3a" >/dev/null 2>/dev/null
status="$?"
if [ "$status" -eq 1 ]; then
   echo "PASS failed logins ignore other auth errors"
else
   echo "FAIL failed logins ignore other auth errors"
   failed=1
fi

expected=$(df -h / | awk '{print $5}' | tail -n 1)
bin/sysprobe.sh samples/auth-mixed.log | grep 'Disk /:' | grep -q "$expected"  >/dev/null 2>/dev/null
status="$?"
if [ "$status" -eq 0 ]; then
   echo "PASS disk line matches df /"
else
   echo "FAIL disk line matches df /"
   failed=1
fi

if bin/sysprobe.sh samples/good.log | grep -q 'PID COMMAND'; then echo "PASS top processes"; else echo "FAIL top processes"; failed=1; fi

PATH=/nonexistent /bin/bash bin/sysprobe.sh samples/good.log >/dev/null 2>&1
if [ "$?" -eq 3 ]; then echo "PASS missing required command"; else echo "FAIL missing required command"; failed=1; fi

if bin/sysprobe.sh samples/good.log | grep -q '^Memory: .* available of '; then echo "PASS memory line"; else echo "FAIL memory line"; failed=1; fi

if bin/sysprobe.sh samples/good.log nosuchsvc | grep -q '^Service: nosuchsvc not found$'; then echo "PASS service not found"; else echo "FAIL service not found"; failed=1; fi

if ! bin/sysprobe.sh samples/good.log nosuchsvc | grep -q '^Recent journal:'; then echo "PASS no journal for unknown service"; else echo "FAIL no journal for unknown service"; failed=1; fi

expected_gw=$(ip route show default | awk '{print $3 " via " $5}'); if ./bin/sysprobe.sh samples/good.log | grep -qxF "Gateway: $expected_gw"; then printf 'PASS gateway\n'; else printf 'FAIL gateway\n'; failed=1; fi

expected_ls=$(ss -Htln | awk '{print $4}' | paste -sd ' '); if ./bin/sysprobe.sh samples/good.log | grep -qxF "Listening: $expected_ls"; then printf 'PASS listening\n'; else printf 'FAIL listening\n'; failed=1; fi

case_dir="$(mktemp -d)"
SYSPROBE_REPORT_DIR="$case_dir" bin/sysprobe.sh samples/auth-mixed.log > "$case_dir.out"
if diff -q "$case_dir.out" "$case_dir"/sysprobe-*.txt > /dev/null; then
  echo "PASS report file matches stdout"
else
  echo "FAIL report file matches stdout"
  failed=1
fi

case_dir="$(mktemp -d)"

chmod 555 "$case_dir" > /dev/null

SYSPROBE_REPORT_DIR="$case_dir" bin/sysprobe.sh samples/auth-mixed.log >/dev/null 2>&1
status=$?
if [ "$status" -eq 4 ]; then
	echo "PASS unwritable report dir"
else
	echo "FAIL unwritable report dir (expected 4, got $status)"
	failed=1
fi

chmod 755 "$case_dir" 
rm -r "$case_dir" > /dev/null

if bin/sysprobe.sh samples/good.log | grep -q '^Address: .'; then echo "PASS address line not empty"; else echo "FAIL address line not empty"; failed=1; fi

if [ "$failed" -eq 1 ]; then
    exit 1
else
    exit 0
fi

