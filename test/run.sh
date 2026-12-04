#!/usr/bin/env bash
# test/run.sh - test nb-secrets against a test double of age, inside a pseudo-terminal
#
# Usage:
#   test/run.sh
#   test/run.sh -h | --help
#
# No real secret and no real passphrase is involved: test/shim/age records the "passphrase" in
# the file instead of encrypting. Commands that need a terminal run in a pseudo-terminal
# (test/pty.py, needs python3).
# Exits 0 if every check passes, 1 otherwise.

# SC2016: the single-quoted bash -c snippets below are meant to expand in the child shell.
# shellcheck disable=SC2016
set -uo pipefail

case "${1:-}" in
  -h|--help) sed -n '2,/^$/{/^$/!p;}' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac

here=$(cd "$(dirname "$0")" && pwd)
NBS="$here/../bin/nb-secrets"
work=$(mktemp -d "${TMPDIR:-/tmp}/nb-secrets-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
export PATH="$here/shim:$PATH"
export NB_SECRETS_DIR="$work/secrets"
mkdir -m 700 "$NB_SECRETS_DIR"
cd "$work" || exit 1

pass=0; fail=0
ok()   { pass=$((pass + 1)); printf '  ok    %s\n' "$1"; }
bad()  { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; [ -n "${2:-}" ] && printf '        %s\n' "$2"; }

# pty <stdin-text> <bash-command>: run the command with a terminal on stdin/stdout/stderr;
# <stdin-text> is typed into it. Sets $out (CRs removed) and $rc.
pty() {
  local text="$1" cmd="$2"
  out=$(printf '%b' "$text" | python3 -I "$here/pty.py" bash -c "$cmd" 2>&1); rc=$?
  out=$(printf '%s' "$out" | tr -d '\r')
}
has()  { printf '%s' "$out" | grep -qF -- "$1"; }
check() { # check <name> <condition...>
  local name="$1"; shift
  if "$@"; then ok "$name"; else bad "$name" "rc=$rc out=$(printf '%s' "$out" | head -3 | tr '\n' '|')"; fi
}
rc_is() { [ "$rc" -eq "$1" ]; }

F="$NB_SECRETS_DIR/t.env.age"
SECRET1='s3cr3t-value-ONE'
SECRET2='second value $with#chars'

echo "help and usage"
out=$("$NBS" -h); rc=$?
check "-h prints usage on stdout, exit 0" bash -c '[ '"$rc"' -eq 0 ] && printf "%s" "$1" | grep -q "^Usage:"' _ "$out"
check "-h starts with Usage, then the description line (emoji, NASEBANAL Secrets, one line)" bash -c 'printf "%s" "$1" | head -1 | grep -q "^Usage: nb-secrets <command>" && printf "%s" "$1" | grep -q "^🔐 NASEBANAL Secrets - keep secrets in passphrase-encrypted files"' _ "$out"
check "-h shows Usage, Also runs as nb secrets, the description, Commands and Options in that order" bash -c 'ln() { printf "%s\n" "$1" | grep -n -E "$2" | head -1 | cut -d: -f1; }; u=$(ln "$1" "^Usage:"); a=$(ln "$1" "^Also runs as: nb secrets"); d=$(ln "$1" "NASEBANAL Secrets - "); c=$(ln "$1" "^Commands:"); o=$(ln "$1" "^Options:"); [ -n "$u" ] && [ "$u" -lt "$a" ] && [ "$a" -lt "$d" ] && [ "$d" -lt "$c" ] && [ "$c" -lt "$o" ]' _ "$out"
out=$(NB_PLUGIN_NAME="nb secrets" "$NBS" -h); rc=$?
check "run through nb (NB_PLUGIN_NAME): the name shown is nb secrets, with no Also-runs-as line" bash -c 'printf "%s" "$1" | head -1 | grep -q "^Usage: nb secrets <command>" && printf "%s" "$1" | grep -q "^🔐 NASEBANAL Secrets - " && ! printf "%s" "$1" | grep -q "Also runs as" && ! printf "%s" "$1" | grep -v "^More: " | grep -q "nb-secrets"' _ "$out"
out=$(NB_PLUGIN_NAME='"'"'x/y; rm'"'"' "$NBS" -h); rc=$?
check "an NB_PLUGIN_NAME other than exactly nb secrets is ignored" bash -c 'printf "%s" "$1" | grep -q "^Usage: nb-secrets <command>"' _ "$out"
out=$("$NBS" -h)
check "-h is a screen: a line each, no command paragraph, ending with where the rest is" bash -c '[ "$(printf "%s\n" "$1" | wc -l)" -le 30 ] && ! printf "%s" "$1" | grep -qE "decrypt in memory|--complete|--only|--stale" && printf "%s\n" "$1" | tail -2 | head -1 | grep -qF "nb-secrets <command> -h" && printf "%s\n" "$1" | tail -1 | grep -qxF "More: https://github.com/nasebanal/nb-secrets"' _ "$out"
out=$(NB_PLUGIN_NAME="nb secrets" "$NBS" -h)
check "through nb, the hint says nb secrets and the address keeps its name" bash -c 'printf "%s" "$1" | grep -qF "nb secrets <command> -h" && printf "%s\n" "$1" | tail -1 | grep -qxF "More: https://github.com/nasebanal/nb-secrets"' _ "$out"
out=$("$NBS" --version); rc=$?
check "--version" bash -c 'printf "%s" "$1" | grep -q "^nb-secrets "' _ "$out"
out=$("$NBS" 2>&1); rc=$?
check "no arguments: usage, exit 1" rc_is 1
out=$("$NBS" bogus 2>&1); rc=$?
check "unknown command: exit 1" rc_is 1

echo "help for each command"
for c in run shell list set delete passwd init migrate seal compare doctor --install --uninstall; do
  for flag in -h --help; do
    out=$(cd "$work" && HOME="$work/nohome" "$NBS" "$c" "$flag" 2>/dev/null </dev/null); rc=$?
    check "$c $flag: its usage and description on stdout, exit 0, no terminal needed" bash -c '[ '"$rc"' -eq 0 ] && printf "%s\n" "$1" | head -1 | grep -qE "^Usage: nb-secrets $2( |$)" && [ "$(printf "%s\n" "$1" | grep -c "^  ")" -ge 1 ]' _ "$out" "$c"
  done
done
check "--install -h / --uninstall -h touch nothing" bash -c '[ ! -e "$1/-h" ] && [ ! -e "$1/--help" ] && [ ! -e "$1/nohome" ]' _ "$work"
out=$("$NBS" run -h)
check "run -h shows its option, not the one of list" bash -c 'printf "%s" "$1" | grep -q -- "--only NAME" && ! printf "%s" "$1" | grep -q -- "--stale DAYS"' _ "$out"
out=$("$NBS" list -h)
check "list -h shows its option and not another command paragraph" bash -c 'printf "%s" "$1" | grep -q -- "--stale DAYS" && ! printf "%s" "$1" | grep -qE -- "--only|add NAME or replace"' _ "$out"
# Each description must be there to its last line, and stop before the next one.
for pair in 'run|the command with empty values.' 'shell|replaces the value from the file.' 'list|also flags variables older than DAYS or undated and exits 1.' 'set|is refused with a pointer to `migrate`.' 'delete|remove NAME after a y/N confirmation.' 'passwd|manager at once: it is the only key to the file.' 'init|there is no recovery.' 'migrate|delete it yourself.' 'seal|A wrong mark is never replaced.' 'compare|The old file is executed as shell code' 'doctor|plaintext (credential.helper=store). Exits 1 if anything is flagged.' '--install|somewhere else, it stops and says so. If DIR is not on your PATH it prints the line to add.' '--uninstall|Your encrypted files are not touched.'; do
  c=${pair%%|*}; last=${pair#*|}
  out=$("$NBS" "$c" -h); rc=$?
  check "$c -h: the whole description, nothing after it" bash -c 'printf "%s\n" "$1" | tail -1 | grep -qF -- "$2"' _ "$out" "$last"
done
out=$("$NBS" --install -h)
check "--install -h stops before the --uninstall description" bash -c '! printf "%s" "$1" | grep -q "remove that link"' _ "$out"
out=$(NB_PLUGIN_NAME="nb secrets" "$NBS" shell -h)
check "a command help run through nb shows nb secrets" bash -c 'printf "%s" "$1" | head -1 | grep -q "^Usage: nb secrets shell " && ! printf "%s" "$1" | grep -q "nb-secrets"' _ "$out"

echo "install"
inst="$work/inst"
out=$("$NBS" --install "$inst/bin" 2>&1); rc=$?
check "--install links the script into DIR (created if missing), exit 0" bash -c '[ '"$rc"' -eq 0 ] && [ -L "$1/bin/nb-secrets" ] && printf "%s" "$2" | grep -q "^Linked "' _ "$inst" "$out"
check "the link points at this script" bash -c '[ "$(cd "$(dirname "$1/bin/nb-secrets")" && cd "$(dirname "$(readlink "$1/bin/nb-secrets")")" && pwd)" = "$(cd "$(dirname "$2")" && pwd)" ]' _ "$inst" "$NBS"
check "--install warns when DIR is not on PATH" bash -c 'printf "%s" "$1" | grep -q "is not on your PATH"' _ "$out"
out=$("$inst/bin/nb-secrets" --install "$inst/bin" 2>&1); rc=$?
check "--install is idempotent, also when run through the link" bash -c '[ '"$rc"' -eq 0 ] && printf "%s" "$1" | grep -q "^Already linked"' _ "$out"
out=$(PATH="$inst/bin:$PATH" "$NBS" --install "$inst/bin" 2>&1)
check "--install prints no PATH note when DIR is on PATH" bash -c '! printf "%s" "$1" | grep -q "PATH"' _ "$out"
out=$("$inst/bin/nb-secrets" --version 2>&1); rc=$?
check "the linked command runs" bash -c '[ '"$rc"' -eq 0 ] && printf "%s" "$1" | grep -q "^nb-secrets "' _ "$out"
mkdir -p "$inst/other"; printf 'not ours\n' > "$inst/other/nb-secrets"
out=$("$NBS" --install "$inst/other" 2>&1); rc=$?
check "--install refuses to replace a file it did not make" bash -c '[ '"$rc"' -eq 1 ] && printf "%s" "$1" | grep -q "already exists" && [ "$(cat "$2/other/nb-secrets")" = "not ours" ]' _ "$out" "$inst"
mkdir -p "$inst/elsewhere"; ln -s /nonexistent/nb-secrets "$inst/elsewhere/nb-secrets"
out=$("$NBS" --install "$inst/elsewhere" 2>&1); rc=$?
check "--install refuses to replace a link to somewhere else (even a dangling one)" bash -c '[ '"$rc"' -eq 1 ] && [ "$(readlink "$1/elsewhere/nb-secrets")" = /nonexistent/nb-secrets ]' _ "$inst"
out=$(HOME="$inst/home" "$NBS" --install 2>&1); rc=$?
check "--install without DIR uses ~/.local/bin" bash -c '[ '"$rc"' -eq 0 ] && [ -L "$1/home/.local/bin/nb-secrets" ]' _ "$inst"
out=$("$NBS" --install a b 2>&1); rc=$?
check "--install with too many arguments: usage, exit 1" rc_is 1

echo "uninstall (the link made by --install)"
out=$("$NBS" --uninstall "$inst/bin" 2>&1); rc=$?
check "--uninstall removes the link --install made, exit 0" bash -c '[ '"$rc"' -eq 0 ] && [ ! -e "$1/bin/nb-secrets" ] && [ ! -L "$1/bin/nb-secrets" ] && printf "%s" "$2" | grep -q "^Removed "' _ "$inst" "$out"
out=$("$NBS" --uninstall "$inst/bin" 2>&1); rc=$?
check "--uninstall with nothing there says so and is not an error" bash -c '[ '"$rc"' -eq 0 ] && printf "%s" "$1" | grep -q "^Nothing to remove"' _ "$out"
out=$("$NBS" --uninstall "$inst/other" 2>&1); rc=$?
check "--uninstall never removes a file it did not link" bash -c '[ '"$rc"' -eq 1 ] && [ "$(cat "$1/other/nb-secrets")" = "not ours" ]' _ "$inst"
out=$("$NBS" --uninstall "$inst/elsewhere" 2>&1); rc=$?
check "--uninstall never removes another program's link (even a dangling one)" bash -c '[ '"$rc"' -eq 1 ] && [ "$(readlink "$1/elsewhere/nb-secrets")" = /nonexistent/nb-secrets ]' _ "$inst"
out=$(HOME="$inst/home" "$NBS" --uninstall 2>&1); rc=$?
check "--uninstall without DIR uses ~/.local/bin" bash -c '[ '"$rc"' -eq 0 ] && [ ! -L "$1/home/.local/bin/nb-secrets" ]' _ "$inst"
out=$("$NBS" --uninstall a b 2>&1); rc=$?
check "--uninstall with too many arguments: usage, exit 1" rc_is 1
out=$("$NBS" -h); 
check "-h lists --install" bash -c 'printf "%s" "$1" | grep -q -- "--install"' _ "$out"

echo "terminal requirement"
out=$("$NBS" set "$F" X </dev/null 2>&1); rc=$?
check "set refuses without a terminal" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "interactive terminal"' _ "$out"
printf 'export Q=1\n' | age -p -o "$work/q.age"
out=$("$NBS" run "$work/q.age" -- true </dev/null 2>&1); rc=$?
check "run refuses without a terminal" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "interactive terminal"' _ "$out"

echo "init"
pty "" "'$NBS' init t"
check "init creates the key pair and no data file" bash -c '[ '"$rc"' -eq 0 ] && [ -f "$1/t.key.age" ] && [ -f "$1/t.pub" ] && [ ! -e "$1/t.env.age" ]' _ "$NB_SECRETS_DIR"
check "init says to save the passphrase" has "password manager"
check "init never prints a private key" bash -c '! printf "%s" "$1" | grep -q "AGE-SECRET-KEY"' _ "$out"
check "init: the key file holds no plaintext private key" bash -c '! grep -q "AGE-SECRET-KEY" "$1/t.key.age" && grep -q "^age1" "$1/t.pub"' _ "$NB_SECRETS_DIR"
check "init: files are mode 600" bash -c 'for x in "$1/t.key.age" "$1/t.pub"; do [ "$(stat -c %a "$x" 2>/dev/null || stat -f %Lp "$x")" = 600 ] || exit 1; done' _ "$NB_SECRETS_DIR"
cp "$NB_SECRETS_DIR/t.key.age" "$work/t.key.before"
pty "" "'$NBS' init t"
check "init refuses to overwrite, nothing changes" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "already exists" && cmp -s "$2/t.key.age" "$3"' _ "$out" "$NB_SECRETS_DIR" "$work/t.key.before"
pty "" "'$NBS' init 'a/b'"
check "init refuses a name with a slash" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "invalid name"' _ "$out"
pty "" "SHIM_STRICT=1 SHIM_PW_ENC=other '$NBS' init u"
check "init with a passphrase that does not verify creates nothing" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "verification failed" && ! ls "$2"/u.* >/dev/null 2>&1' _ "$out" "$NB_SECRETS_DIR"
out=$("$NBS" init x </dev/null 2>&1); rc=$?
check "init refuses without a terminal" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "interactive terminal"' _ "$out"

echo "set / list"
pty "$SECRET1\n" "'$NBS' set '$F' API_TOKEN"
check "set creates a new file" rc_is 0
check "set reports added" has "added: API_TOKEN"
check "set never prints the value" bash -c '! printf "%s" "$1" | grep -qF "$2"' _ "$out" "$SECRET1"
check "file mode is 600" bash -c '[ "$(stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1")" = 600 ]' _ "$F"
pty "$SECRET2\n" "'$NBS' set '$F' DB_PASSWORD"
check "set adds a second variable" has "added: DB_PASSWORD"
pty "" "'$NBS' list '$F'"
check "list shows both names" bash -c 'printf "%s" "$1" | grep -q API_TOKEN && printf "%s" "$1" | grep -q DB_PASSWORD' _ "$out"
check "list shows today's date" has "$(date +%F)"
check "list never prints a value" bash -c '! printf "%s" "$1" | grep -qF "$2"' _ "$out" "$SECRET1"
pty "" "'$NBS' list"
check "list (no file) shows the data files, not the key files" bash -c 'printf "%s" "$1" | grep -q "t.env.age" && ! printf "%s" "$1" | grep -q "key.age"' _ "$out"
rm -f "$work/log"
pty "no-passphrase\n" "SHIM_LOG='$work/log' '$NBS' set '$F' NOPASS"
check "set encrypts to the public key: no age -p call, one key decryption" bash -c '[ '"$rc"' -eq 0 ] && ! grep -qx p "$1" && grep -qx r "$1" && [ "$(grep -cx d "$1")" -eq 1 ]' _ "$work/log"
pty "x\n" "'$NBS' set '$NB_SECRETS_DIR/nokey.env.age' X"
check "set without a key pair fails and points to init" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "nb-secrets init nokey"' _ "$out"
cp "$work/q.age" "$work/q.before"
pty "x\n" "'$NBS' set '$work/q.age' X"
check "set on an old-format file fails and points to migrate" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "nb-secrets migrate" && cmp -s "$2" "$3" && [ ! -e "$2.new" ]' _ "$out" "$work/q.age" "$work/q.before"
pty "y\n" "'$NBS' delete '$work/q.age' Q"
check "delete on an old-format file fails and points to migrate" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "nb-secrets migrate" && cmp -s "$2" "$3" && [ ! -e "$2.new" ]' _ "$out" "$work/q.age" "$work/q.before"
pty "v2\n" "'$NBS' set '$F' API_TOKEN"
check "set replaces an existing name" has "replaced: API_TOKEN"
pty "x\n" "'$NBS' set '$F' PATH"
check "set refuses PATH" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q refusing' _ "$out"
pty "x\n" "'$NBS' set '$F' 'bad name'"
check "set refuses an invalid name" bash -c '[ '"$rc"' -ne 0 ]' 
pty "\n" "'$NBS' set '$F' EMPTY"
check "set refuses an empty value" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "empty value"' _ "$out"
pty "piped-value\n" "echo piped | '$NBS' set '$F' FROM_PIPE"
check "set reads the value from a pipe" has "added: FROM_PIPE"

echo "run"
pty "" "'$NBS' run '$F' -- sh -c 'echo \"len=\${#DB_PASSWORD} api=\$API_TOKEN\"'"
check "run exports the variables to the command" has "len=${#SECRET2} api=v2"
pty "" "'$NBS' run --only DB_PASSWORD '$F' -- sh -c 'echo \"db=\${DB_PASSWORD:+set} api=\${API_TOKEN:-unset}\"'"
check "run --only passes only the named variable" has "db=set api=unset"
pty "" "'$NBS' run --only NOPE '$F' -- echo ran"
check "run --only stops on an unknown name, command not run" bash -c '[ '"$rc"' -ne 0 ] && ! printf "%s" "$1" | grep -qx ran' _ "$out"
pty "" "SHIM_PW=wrong '$NBS' run '$F' -- echo ran"
check "run with a wrong passphrase does not run the command" bash -c '[ '"$rc"' -ne 0 ] && ! printf "%s" "$1" | grep -qx ran && printf "%s" "$1" | grep -q "decrypt failed"' _ "$out"
pty "" "'$NBS' run '$F' -- echo -h"
check "-h after the command to run reaches that command" bash -c '[ '"$rc"' -eq 0 ] && printf "%s" "$1" | grep -qx -- -h' _ "$out"
pty "" "'$NBS' run '$F' -- sh -c 'exit 7'"
check "run returns the command's exit status" rc_is 7
pty "" "API_TOKEN=outer '$NBS' run '$F' -- true; echo \"after=\${DB_PASSWORD:-gone}\""
check "run leaves nothing in the calling shell" has "after=gone"

echo "passphrase retries"
rm -f "$work/cnt"
pty "" "SHIM_FAIL_FIRST=2 SHIM_STATE='$work/cnt' '$NBS' run '$F' -- echo ran"
check "run: a wrong passphrase is asked again; the third try works" bash -c '[ '"$rc"' -eq 0 ] && printf "%s" "$1" | grep -qx ran && [ "$(cat "$2")" = 3 ]' _ "$out" "$work/cnt"
rm -f "$work/cnt"
pty "" "SHIM_FAIL_FIRST=3 SHIM_STATE='$work/cnt' '$NBS' run '$F' -- echo ran"
check "run: three wrong passphrases end it, command not run" bash -c '[ '"$rc"' -ne 0 ] && ! printf "%s" "$1" | grep -qx ran && printf "%s" "$1" | grep -q "decrypt failed" && [ "$(cat "$2")" = 3 ]' _ "$out" "$work/cnt"
rm -f "$work/cnt"
pty "" "SHIM_FAIL_FIRST=1 SHIM_STATE='$work/cnt' '$NBS' run '$work/q.age' -- echo ran"
check "run on an old-format file asks again too" bash -c '[ '"$rc"' -eq 0 ] && printf "%s" "$1" | grep -qx ran && [ "$(cat "$2")" = 2 ]' _ "$out" "$work/cnt"

echo "shell"
# A stand-in for the interactive shell: reports what it was given (lengths and set/unset only).
cat > "$work/fakeshell" <<'FAKE'
#!/bin/sh
echo "label=$NB_SECRETS_ACTIVE db=${DB_PASSWORD:+set} api=${API_TOKEN:-unset} args=$# umask=$(umask)"
exit "${FAKE_RC:-0}"
FAKE
chmod 700 "$work/fakeshell"
pty "" "umask 022; SHELL='$work/fakeshell' '$NBS' shell '$F'; echo \"after=\${DB_PASSWORD:-gone}\""
check "shell starts \$SHELL with the variables and the marker, no arguments" has "label=t db=set api=v2 args=0"
check "shell keeps the caller's umask" has "umask=0022"
check "shell says how to leave" has "type exit to leave"
check "shell leaves nothing in the calling shell" has "after=gone"
check "shell never prints a value" bash -c '! printf "%s" "$1" | grep -qF "$2"' _ "$out" "$SECRET2"
pty "" "SHELL='$work/fakeshell' '$NBS' shell --only DB_PASSWORD '$F'"
check "shell --only passes only the named variable" has "db=set api=unset"
pty "" "FAKE_RC=7 SHELL='$work/fakeshell' '$NBS' shell '$F'"
check "shell returns the shell's exit status" rc_is 7
pty "" "SHIM_PW=wrong SHELL='$work/fakeshell' '$NBS' shell '$F'"
check "shell with a wrong passphrase starts no shell" bash -c '[ '"$rc"' -ne 0 ] && ! printf "%s" "$1" | grep -qE "label=|type exit"' _ "$out"
pty "" "NB_SECRETS_ACTIVE=other SHELL='$work/fakeshell' '$NBS' shell '$F'"
check "shell refuses to nest" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "already in a secrets shell" && ! printf "%s" "$1" | grep -q "label="' _ "$out"
export ODD="$work/a%n\$(x).env.age"
cp "$work/q.age" "$ODD"
pty "" "SHELL='$work/fakeshell' '$NBS' shell \"\$ODD\""
check "shell keeps only plain characters in the marker" has "label=a_n__x_ "
pty "" "SHELL='$work/fakeshell' '$NBS' shell '$F' extra"
check "shell takes no command" bash -c '[ '"$rc"' -ne 0 ] && ! printf "%s" "$1" | grep -q "label="' _ "$out"
out=$(SHELL="$work/fakeshell" "$NBS" shell "$F" 2>&1 </dev/null); rc=$?
check "shell refuses to run without a terminal" bash -c '[ '"$rc"' -ne 0 ] && ! printf "%s" "$1" | grep -q "label="' _ "$out"

echo "delete"
pty "n\n" "'$NBS' delete '$F' FROM_PIPE"
check "delete answered n changes nothing" has "cancelled"
pty "y\n" "'$NBS' delete '$F' FROM_PIPE"
check "delete answered y removes it" has "deleted: FROM_PIPE"
pty "y\n" "'$NBS' delete '$F' NOT_THERE"
check "delete of an unknown name fails" bash -c '[ '"$rc"' -ne 0 ]'

echo "migrate"
pty "" "'$NBS' migrate '$work/q.age' q2"
check "migrate writes the key pair and the data file" bash -c '[ '"$rc"' -eq 0 ] && printf "%s" "$1" | grep -q "^migrated" && [ -f "$2/q2.key.age" ] && [ -f "$2/q2.pub" ] && [ -f "$2/q2.env.age" ]' _ "$out" "$NB_SECRETS_DIR"
check "migrate keeps the old file" cmp -s "$work/q.age" "$work/q.before"
pty "" "'$NBS' run '$NB_SECRETS_DIR/q2.env.age' -- sh -c 'echo q=\$Q'"
check "the migrated file gives the same variable" has "q=1"
pty "" "'$NBS' migrate '$work/q.age' q2"
check "migrate refuses an existing name" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "already exists"' _ "$out"
pty "" "'$NBS' migrate '$F' q3"
check "migrate refuses a file that already has a key pair" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "already has a key pair"' _ "$out"
pty "" "SHIM_BREAK_VERIFY=1 '$NBS' migrate '$work/q.age' q4"
check "migrate with a failed verification creates nothing" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "verification failed" && ! ls "$2"/q4.* >/dev/null 2>&1' _ "$out" "$NB_SECRETS_DIR"

echo "failed verification keeps the file"
cp "$F" "$work/before.age"
pty "v3\n" "SHIM_BREAK_VERIFY=1 '$NBS' set '$F' API_TOKEN"
check "set that fails verification: error, file unchanged, no .new" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "verification failed" && cmp -s "$2" "$3" && [ ! -e "$2.new" ]' _ "$out" "$F" "$work/before.age"
pty "y\n" "SHIM_BREAK_VERIFY=1 '$NBS' delete '$F' API_TOKEN"
check "delete that fails verification: error, file unchanged, no .new" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "verification failed" && cmp -s "$2" "$3" && [ ! -e "$2.new" ]' _ "$out" "$F" "$work/before.age"
pty "" "'$NBS' list '$F'"
check "the file still has its variables" bash -c '[ '"$rc"' -eq 0 ] && printf "%s" "$1" | grep -q API_TOKEN && printf "%s" "$1" | grep -q DB_PASSWORD' _ "$out"

echo "passwd"
cp "$NB_SECRETS_DIR/t.key.age" "$work/t.key.before"
pty "" "SHIM_STRICT=1 SHIM_PW=pw SHIM_PW_ENC=other '$NBS' passwd '$F'"
check "passwd that fails verification: error, key and data file unchanged, no .new" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "verification failed" && cmp -s "$2/t.key.age" "$3" && cmp -s "$4" "$5" && [ ! -e "$2/t.key.age.new" ]' _ "$out" "$NB_SECRETS_DIR" "$work/t.key.before" "$F" "$work/before.age"
pty "" "SHIM_PW=pw SHIM_PW_ENC=newpw '$NBS' passwd '$F'"
check "passwd re-encrypts the key under the new passphrase" has "passphrase changed"
check "passwd changed the key file and not the data file" bash -c '! cmp -s "$1/t.key.age" "$2" && cmp -s "$3" "$4"' _ "$NB_SECRETS_DIR" "$work/t.key.before" "$F" "$work/before.age"
pty "" "SHIM_PW=pw '$NBS' list '$F'"
check "the old passphrase no longer opens the file" bash -c '[ '"$rc"' -ne 0 ]'
pty "" "SHIM_PW=newpw '$NBS' list '$F'"
check "the new passphrase opens the file" bash -c '[ '"$rc"' -eq 0 ] && printf "%s" "$1" | grep -q API_TOKEN' _ "$out"
printf 'export L=1\n' | age -p -o "$work/lg.age"
pty "" "SHIM_PW=pw SHIM_PW_ENC=newpw '$NBS' passwd '$work/lg.age'"
check "passwd on an old-format file re-encrypts that file" has "passphrase changed"
export SHIM_PW=newpw

echo "list --stale"
old=$(date -v-120d +%F 2>/dev/null || date -d '120 days ago' +%F)
S="$NB_SECRETS_DIR/stale.env.age"
printf 'export OLD1=x  # updated=%s\nexport NEW1=y  # updated=%s\nexport NODATE=z\n' "$old" "$(date +%F)" | SHIM_PW=newpw age -p -o "$S"
pty "" "'$NBS' list --stale 90 '$S'"
check "--stale flags old and undated, exits 1" bash -c '[ '"$rc"' -eq 1 ] && printf "%s" "$1" | grep -q "OLD1.*older than 90" && printf "%s" "$1" | grep -q "NODATE.*no date" && ! printf "%s" "$1" | grep "NEW1" | grep -q "<-"' _ "$out"
pty "" "'$NBS' list --stale 400 '$S'"
check "--stale 400 flags only the undated one" bash -c 'printf "%s" "$1" | grep -q "NODATE.*no date" && ! printf "%s" "$1" | grep "OLD1" | grep -q "<-"' _ "$out"

echo "compare"
printf 'export A=1\nexport B=2\nexport C=3\nexport PATH=/x:$PATH\n' | SHIM_PW=newpw age -p -o "$work/c.age"
printf 'export A=1\nexport B=different\n#export C=3\nexport PATH=/nowhere\n' > "$work/old.env"
pty "" "'$NBS' compare '$work/old.env' '$work/c.age'"
check "compare: OK for equal" bash -c 'printf "%s" "$1" | grep -Eq "^A +OK"' _ "$out"
check "compare: DIFF for different" bash -c 'printf "%s" "$1" | grep -Eq "^B +DIFF"' _ "$out"
check "compare: MISSING-IN-OLD for commented-out" bash -c 'printf "%s" "$1" | grep -Eq "^C +MISSING-IN-OLD"' _ "$out"
check "compare: skips PATH with a warning and survives it" bash -c 'printf "%s" "$1" | grep -q "PATH is defined"' _ "$out"
check "compare: exit 1 when something differs" rc_is 1
check "compare never prints a value" bash -c '! printf "%s" "$1" | grep -q "different"' _ "$out"

echo "verification mark"
export M="$NB_SECRETS_DIR/t.env.age"
cp "$M" "$work/m.good"
PUB=$(cat "$NB_SECRETS_DIR/t.pub")
# Independent check with a standard HMAC implementation (the shim files are base64 after line 1).
out=$(python3 -I - "$NB_SECRETS_DIR/t.key.age" "$M" <<'EOF'
import base64, hashlib, hmac, sys
def body(p): return base64.b64decode(open(p,'rb').read().split(b'\n',1)[1])
secret=[l for l in body(sys.argv[1]).split(b'\n') if l.startswith(b'AGE-SECRET-KEY-')][0]
key=hashlib.sha256(b'nb-secrets mac v1\n'+secret).hexdigest().encode()
content,mark=body(sys.argv[2]).rstrip(b'\n').rsplit(b'\n',1)
print('same' if mark==b'# nb-mac=v1:'+hmac.new(key,content,hashlib.sha256).hexdigest().encode() else 'different')
EOF
); rc=$?
check "the mark is the HMAC-SHA256 of the content" bash -c '[ "$1" = same ]' _ "$out"
# forge: what someone with only the public key can write
forge() { printf '%b' "$1" | age -r "$PUB" -o "$M"; }
forged="export API_TOKEN=evil\ntouch '$work/pwned'\n"
forge "$forged"
pty "" "'$NBS' run '$M' -- echo ran"
check "run refuses a file without a mark and executes nothing of it" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "no verification mark" && ! printf "%s" "$1" | grep -qx ran && [ ! -e "$2/pwned" ]' _ "$out" "$work"
forge "${forged}# nb-mac=v1:$(printf '0%.0s' {1..64})\n"
cp "$M" "$work/m.forged"
for c in "run '$M' -- echo ran" "shell '$M'" "list '$M'" "set '$M' X" "delete '$M' API_TOKEN" "compare '$work/old.env' '$M'" "seal '$M'"; do
  case "$c" in
    set*) pty "" "echo v | '$NBS' $c" ;;
    *) pty "y\n" "SHELL='$work/fakeshell' '$NBS' $c" ;;
  esac
  check "${c%% *} refuses a wrong mark; nothing executed or changed" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "failed verification" && [ ! -e "$2/pwned" ] && cmp -s "$3" "$2/m.forged"' _ "$out" "$work" "$M"
done
# a changed line under the original mark
tail -n +2 "$work/m.good" | base64 -d | sed 's/^export API_TOKEN=.*/export API_TOKEN=changed/' | age -r "$PUB" -o "$M"
pty "" "'$NBS' run '$M' -- echo ran"
check "run refuses changed content under the old mark" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "failed verification"' _ "$out"
# lines appended after a good mark
{ tail -n +2 "$work/m.good" | base64 -d; echo "touch '$work/pwned'"; } | age -r "$PUB" -o "$M"
pty "" "'$NBS' run '$M' -- echo ran"
check "run refuses lines appended after the mark" bash -c '[ '"$rc"' -ne 0 ] && [ ! -e "$2/pwned" ]' _ "$out" "$work"
pty "y\n" "'$NBS' seal '$M'"
check "seal refuses a file whose mark is not on the last line" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "not sealed" && [ ! -e "$2/pwned" ]' _ "$out" "$work"

echo "seal"
forge "$forged"
pty "y\n" "'$NBS' seal '$M'"
check "seal refuses a line that is not an assignment or a comment" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "not sealed" && [ ! -e "$2/pwned" ]' _ "$out" "$work"
forge '# by hand\nexport H=1\n'
cp "$M" "$work/m.hand"
pty "n\n" "'$NBS' seal '$M'"
check "seal answered n changes nothing" bash -c '[ '"$rc"' -ne 0 ] && cmp -s "$1" "$2"' _ "$M" "$work/m.hand"
pty "y\n" "'$NBS' seal '$M'"
check "seal answered y marks the file and lists names" bash -c '[ '"$rc"' -eq 0 ] && printf "%s" "$1" | grep -q "^sealed" && printf "%s" "$1" | grep -q " H "' _ "$out"
pty "" "'$NBS' run '$M' -- sh -c 'echo h=\$H'"
check "a sealed file runs" has "h=1"
pty "" "'$NBS' seal '$M'"
check "seal on a sealed file says so" has "already sealed"
pty "" "'$NBS' seal '$work/lg.age'"
check "seal refuses an old-format file" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "nb-secrets migrate"' _ "$out"
cp "$work/m.good" "$M"

echo "old bash"
if [ -x /bin/bash ] && [ "$(/bin/bash -c 'echo ${BASH_VERSINFO[0]}')" -lt 4 ]; then
  pty "" "/bin/bash '$NBS' run '$M' -- echo ran"
  check "bash 3.2: refused, command not run" bash -c '[ '"$rc"' -ne 0 ] && printf "%s" "$1" | grep -q "needs bash 4" && ! printf "%s" "$1" | grep -qx ran' _ "$out"
  out=$(/bin/bash "$NBS" -h); rc=$?
  check "bash 3.2: help still works" rc_is 0
else
  echo "  skip  no bash older than 4 here"
fi

echo "completion"
out=$("$NBS" --complete "")
check "--complete lists init and migrate" bash -c 'printf "%s\n" "$1" | grep -qx init && printf "%s\n" "$1" | grep -qx migrate' _ "$out"
out=$("$NBS" --complete migrate "")
check "--complete offers the data files for migrate, not the key files" bash -c 'printf "%s" "$1" | grep -q "t.env.age" && ! printf "%s" "$1" | grep -q "key.age"' _ "$out"

echo "doctor"
good="$work/good"; mkdir -m 700 "$good"; : > "$good/a.age"; chmod 600 "$good/a.age"; : > "$good/a.pub"; chmod 600 "$good/a.pub"
pty "" "NB_SECRETS_DIR='$good' HOME='$work/home' '$NBS' doctor"
check "doctor: passes on a clean directory (ignoring git)" bash -c 'printf "%s" "$1" | grep -q "700" && printf "%s" "$1" | grep -q "1 .age file"' _ "$out"
badd="$work/bad"; mkdir -m 755 "$badd"; : > "$badd/b.age"; chmod 644 "$badd/b.age"; : > "$badd/plain.env"; : > "$badd/c.age.new"; : > "$badd/b.pub"; chmod 644 "$badd/b.pub"; : > "$badd/d.pub.new"
pty "" "NB_SECRETS_DIR='$badd' HOME='$work/home' '$NBS' doctor"
check "doctor: flags mode, plaintext and leftover temp file; exit 1" bash -c '[ '"$rc"' -eq 1 ] && printf "%s" "$1" | grep -q "mode 755" && printf "%s" "$1" | grep -q "mode 644" && printf "%s" "$1" | grep -q "plain.env" && printf "%s" "$1" | grep -q "leftover temp" && printf "%s" "$1" | grep -q "b.pub is mode 644" && printf "%s" "$1" | grep -q "d.pub.new"' _ "$out"
out=$(NB_SECRETS_DIR="$good" HOME="$work/home" "$NBS" doctor 2>&1 </dev/null); rc=$?
check "doctor needs no terminal and no passphrase" bash -c 'printf "%s" "$1" | grep -q "age installed"' _ "$out"

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
