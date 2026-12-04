# Integration check against the real age

`test/run.sh` uses a test double of `age`, so it cannot catch a wrong `age` flag or a change in how `age` behaves. Run this by hand after changing how `nb-secrets` calls `age`, and after upgrading `age`. It uses a throw-away directory and dummy values only; it never touches `~/.secrets`.

```bash
export NB_SECRETS_DIR="$(mktemp -d)"; chmod 700 "$NB_SECRETS_DIR"
NBS="$PWD/bin/nb-secrets"; F="$NB_SECRETS_DIR/it.env.age"
```

Passphrase prompts: use a throw-away one (for example `test`) everywhere, except where stated.

1. Init: `$NBS init it`: choose `test` twice, then once more to verify. Expect `created: .../it.key.age and .../it.pub`, no `it.env.age`, both files mode `-rw-------`. `head -1 "$NB_SECRETS_DIR/it.pub"` is one `age1...` line; `grep -c AGE-SECRET-KEY "$NB_SECRETS_DIR/it.key.age"` prints `0` (the key file is encrypted).
2. Real age forms (the test double cannot check these): `age-keygen` prints a key file with a `# public key: age1...` comment and an `AGE-SECRET-KEY-1...` line; `age-keygen -y <(age-keygen)` prints one `age1...` line; `age -d -i <(age -d "$NB_SECRETS_DIR/it.key.age") <file>` works on a file made with `age -r "$(cat "$NB_SECRETS_DIR/it.pub")" -o <file>` (steps 3 and 4 exercise all of it).
3. Add: `$NBS set "$F" TEST1`: one passphrase prompt (`test`, to read the key), then type a value (nothing is echoed). It must NOT ask for a passphrase to write. Expect `added: TEST1`.
4. Add a second, replace, pipe: `$NBS set "$F" TEST2` (`added: TEST2`; one prompt), run it again (`replaced: TEST2`), `echo piped | $NBS set "$F" TEST3` (`added: TEST3`). `$NBS list "$F"` shows the three names, today's date on each, and no `it.env.age.new` is left.
5. Run: `$NBS run "$F" -- sh -c 'echo "T2=${#TEST2} T3=${#TEST3}"'` prints the value lengths (not the values). Then `echo ${#TEST2}` in your shell prints `0`. `env | grep -c AGE-SECRET` in a `$NBS shell "$F"` prompt prints `0`.
6. Only: `$NBS run --only TEST3 "$F" -- sh -c 'echo "T2=${TEST2:-unset} T3=${TEST3:-unset}"'` prints `T2=unset T3=<value>`.
7. Wrong passphrase: run step 5 and type a wrong one first, then `test`: expect `decrypt failed; try again (1 of 3 used)` and then the command output. Type three wrong ones: expect `decrypt failed` and no output from the command.
8. Delete: `$NBS delete "$F" TEST1`, answer `y`; expect `deleted: TEST1` (one passphrase prompt).
9. Passwd: `cp "$F" before.age; $NBS passwd "$F"`: current `test`, new twice (for example `test2`), new once more. Expect `passphrase changed`, `cmp "$F" before.age` silent (the data file is untouched), and `$NBS list "$F"` fails with `test` and works with `test2`. Empty answer to the new passphrase (age generates one) must end in `verification failed` when you then type `test2` at the verify prompt; the key file stays as it was.
10. Migrate: `echo 'export OLD1=a' | age -p -o old.age` (passphrase `test`), then `$NBS migrate old.age mig` (old `test`, new `test3` twice, once more). Expect `migrated`, `old.age` still there, `$NBS list "$NB_SECRETS_DIR/mig.env.age"` shows `OLD1` (with `test3`), and `$NBS set old.age X` refuses with a pointer to `migrate`. Delete `old.age`.
11. Stale: `$NBS list --stale 90 "$F"` (passphrase `test2`) flags nothing older (all dated today) but exits 1 for any undated line; `echo $?` after it.
12. Compare: `printf 'export TEST2=<the value you typed>\n' > old.env`, then `$NBS compare old.env "$F"` shows `TEST2  OK`. Delete `old.env`.
13. Doctor: `$NBS doctor` (with `NB_SECRETS_DIR` still set) is clean for the directory.
14. Modes: `ls -ld "$NB_SECRETS_DIR"; ls -l "$NB_SECRETS_DIR"` show `drwx------` and `-rw-------` on every file; no `*.new` is left.
15. Mark: `printf 'export EVIL=1\n' | age -r "$(cat "$NB_SECRETS_DIR/it.pub")" -o forged.age; cp "$F" good.age; cp forged.age "$F"`: `$NBS run "$F" -- echo ran` says `no verification mark` and prints no `ran`. `$NBS seal "$F"`, answer `n`: nothing changes. Restore with `cp good.age "$F"`.
16. Shell: `$NBS shell "$F"` asks for the passphrase once and gives a prompt. In it, `echo ${#TEST2}` prints the value length (not the value) and `$NBS shell "$F"` is refused. Press Ctrl-C at the prompt (you stay in the shell), then `exit`; `echo ${#TEST2}` prints `0`.
17. Clean up: `rm -r "$NB_SECRETS_DIR"; unset NB_SECRETS_DIR`.

Any step that differs from what is written here is a bug: report it with the step number (never with a value).
