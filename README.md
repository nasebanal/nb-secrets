# NASEBANAL Secrets

Keep secrets in passphrase-encrypted files and hand them to a command only when you type the passphrase. One small bash script on top of [age](https://github.com/FiloSottile/age); no server, no account. The only key file is the private key, itself encrypted under your passphrase.

## 📋 Table of Contents

- [Overview](#overview)
- [Requirements](#requirements)
- [Terms of use](#terms-of-use)
- [Getting Started](#getting-started)
- [Commands](#commands)
- [File format](#file-format)
- [Limits](#limits)
- [Testing](#testing)
- [Security](#security)
- [License](#license)

## 🚀 Overview

Plaintext `.env` files and shell profiles are where secrets leak: into a repository, a backup, a screen share, or a tool (an AI coding agent, an editor plugin) that can read your files. `nb-secrets` moves them into files that are useless without a passphrase, and makes every use a deliberate step:

- **Encrypted at rest**: each secret file is encrypted to a public key; the matching private key is itself encrypted with `age -p` (passphrase, scrypt), one passphrase per name, kept in your password manager. Reading asks for the passphrase; writing (`set`, `delete`) uses the public key only, so a typo can never change the passphrase. The plaintext (and the private key) never touches the disk.
- **Used by hand**: `nb-secrets run` decrypts in memory, exports the variables to one command only, and leaves nothing in your shell. It refuses to run without an interactive terminal, because the passphrase is asked for there.
- **A shell for longer tasks**: `nb-secrets shell` asks once and opens a subshell that has the variables until you `exit`. Your current shell is never changed.
- **No way to print a value**: there is deliberately no `get`. A value on screen ends up in terminal logs and screen shares. To check a value, `compare` its hash with the old source.
- **Least privilege**: `run --only NAME,...` passes a command just the variables it needs.
- **Rotation reminders**: `set` stamps each line with the date; `list --stale 90` flags the old and undated ones.
- **Health check**: `doctor` verifies permissions, stray plaintext and a few related settings without decrypting anything.

## 📦 Requirements

### Platform
- macOS or Linux

### Commands
- [`age`](https://github.com/FiloSottile/age) 1.1 or later (passphrase mode); developed with 1.3.2. **Required**: `nb-secrets` does the file handling, `age` does the cryptography. `brew install age`, or your distribution's package.
- `bash` 4 or later, **required**; developed and tested with 5.3. macOS ships bash 3.2 as `/bin/bash`, which `nb-secrets` refuses to run with: `brew install bash` and have it before `/bin` on your `PATH`.
- Ordinary tools: `sed`, `awk`, `grep`, `sort`, `comm`, `cut`, `date`, `stat`, and `shasum` or `sha256sum`.
- `git` (optional): only `doctor` uses it, to check `credential.helper`.

### Environment
- `NB_SECRETS_DIR` (optional): where `list` looks and `doctor` checks. Default `~/.secrets`.

## ⚖️ Terms of use

`nb-secrets` is only as safe as the way it is used. It assumes all of the following:

1. **A person types the passphrase on an interactive terminal.** Commands that decrypt refuse to run without a tty. Do not work around that (for example by feeding the passphrase from a script): the human step is the protection.
2. **One passphrase per name, kept in a password manager.** There is no recovery: a lost passphrase is a lost key, and with it every file of that name. Keep the master copy of every value in the password manager; the encrypted files are working copies for pushing values to where they are used.
3. **The directory is private**: `~/.secrets` mode `700`, files `600` (`nb-secrets doctor` checks it). Do not put plaintext files in it.
4. **You trust the commands you run with `run`**, and everything you start inside `shell`. They receive the variables in their environment, and any child process they start does too.
5. **You trust the files you `source`.** A secret file is shell code; `run` and `compare` execute it. Do not use a file you did not write or a value you do not control.
6. **You understand the [Limits](#limits).** This protects against accidents and casual reads. It does not protect against an attacker who already runs as you.

## 🛠 Getting Started

```bash
# 1. install age and a current bash (once)
brew install age bash

# 2. put the script on your PATH
git clone https://github.com/nasebanal/nb-secrets.git
nb-secrets/bin/nb-secrets --install      # links it into ~/.local/bin (or a directory you name); put that on your PATH
                                         # (nb-secrets --uninstall removes that link again)

# 3. create a key pair (choose a passphrase, save it in your password manager), then add variables
#    (values are typed hidden; the plaintext never touches the disk)
nb-secrets init deploy                       # makes ~/.secrets/deploy.key.age and deploy.pub
nb-secrets set ~/.secrets/deploy.env.age API_TOKEN
nb-secrets set ~/.secrets/deploy.env.age DB_PASSWORD

# 4. use it
nb-secrets list ~/.secrets/deploy.env.age                      # names and dates, never values
nb-secrets run ~/.secrets/deploy.env.age -- ./deploy.sh        # the command gets the variables
nb-secrets run --only API_TOKEN ~/.secrets/deploy.env.age -- ./call-api.sh
nb-secrets shell ~/.secrets/deploy.env.age                     # a subshell with the variables; exit to leave
nb-secrets set ~/.secrets/deploy.env.age NEW_TOKEN             # add or replace (the value is typed hidden)
nb-secrets doctor
```

`set` adds the [verification mark](#commands) by itself, so files you create this way never need `seal`.

With the [`nb` command](https://github.com/nasebanal/nb-cli) (0.15.0 or later) installed, every command above also runs as `nb secrets ...` (`nb` runs `nb-<name>` from your PATH), and `nb -h` lists it: `nb secrets list ~/.secrets/deploy.env.age` is the same as `nb-secrets list ~/.secrets/deploy.env.age`. `nb-secrets` itself needs neither `nb` nor Node. Tab completion (`nb secrets <TAB>`, and the `.age` files after `run` / `list` / `set`) needs one line in `~/.zshrc`, after `compinit`: `source <(nb completion zsh)` (nb 1.1.0 or later; see [Tab completion](https://github.com/nasebanal/nb-cli#tab-completion)). It lists names only: nothing is decrypted.

One name is three files: `deploy.key.age` (the private key under the passphrase), `deploy.pub` (the public key, plaintext) and `deploy.env.age` (the variables). Reading decrypts the key into memory, once per command, and drops it when the command ends.

Moving from a plaintext shell file you already use: `nb-secrets init x`, then `age -r "$(cat ~/.secrets/x.pub)" -o ~/.secrets/x.env.age old.env`, then `chmod 600 ~/.secrets/x.env.age`, then `nb-secrets seal ~/.secrets/x.env.age` (adds the verification mark), then `nb-secrets compare old.env ~/.secrets/x.env.age` and expect `OK` on every line before you delete the old file.

Files made the old way (plain `age -p`, no key pair) can still be read by every command. `set` and `delete` refuse them: move one with `nb-secrets migrate ~/.secrets/old.env.age newname` (the old file is kept; delete it yourself once the new one checks out).

## 📖 Commands

Every command answers `-h` / `--help` (`nb-secrets run -h`) with its own usage; no passphrase is asked. Only the word right after the command counts, so in `run <file.age> -- <command> -h` the `-h` goes to `<command>`.

| Command | What it does |
|---|---|
| `run [--only NAME,...] <file.age> -- <command>` | Decrypt in memory and run the command with the variables exported to it only. Stops if decryption fails or the file is empty. `--only` passes just the named variables and stops if one is missing |
| `shell [--only NAME,...] <file.age>` | Open `$SHELL` as a subshell that has the variables; `exit` drops them. For several commands in a row without retyping the passphrase. Refuses to nest. See [The secrets shell](#the-secrets-shell) |
| `list [--stale DAYS] [file.age]` | Without a file: the data files in the directory (no passphrase; the `.key.age` files are not listed). With a file: variable names and the date each was last written; `--stale` flags older or undated ones and exits 1 |
| `set <file.age> NAME` | Add or replace one variable. The value is typed hidden, or read from the first line of stdin when piped; never an argument. Encrypts to the public key and asks for no passphrase beyond the one that reads the file. Creates the file if it does not exist (after `init`); refuses an old-format file |
| `delete <file.age> NAME` | Remove one variable after a y/N prompt |
| `init <name>` | Create `<name>.key.age` and `<name>.pub`: a new key pair, the private key under a passphrase you type twice and once more to verify. Refuses to overwrite anything |
| `migrate <old.age> <name>` | Move an old passphrase-only file to a key pair: decrypt with the old passphrase, write the three new files, check they decrypt to the same content. The old file is kept |
| `passwd <file.age>` | Change the passphrase of the file's private key: current, new twice, new once more to verify; replaces the key file only if the re-read key matches. The data file is not touched |
| `seal <file.age>` | Add the verification mark to a data file that has none (written by an earlier version, or directly with `age -r`). It trusts the content as it is, so use it only on a file you know you made. Lists the names, refuses lines that are not `NAME=value` or comments, asks y/N; never replaces a wrong mark |
| `compare <old-shell-file> <file.age>` | Per variable: `OK` / `DIFF` / `MISSING-IN-OLD` by SHA-256 of the values; prints no value |
| `--install [DIR]` | Link this script into `DIR` (default `~/.local/bin`) so `nb-secrets` is on your PATH. A symlink, so `git pull` updates it; it never replaces a file or link it did not make, and prints the line to add to your shell if `DIR` is not on your PATH |
| `--uninstall [DIR]` | Remove that link from `DIR` (default `~/.local/bin`). It removes only a link that points to this script, never a file or another program's link, and says so when there is nothing to remove. Your encrypted files are not touched. |
| `doctor` | Check permissions, stray plaintext, leftover temp files, `~/.secrets.env`, Claude Code deny rules (if installed) and git `credential.helper`, without decrypting |

`nb-secrets -h` lists the commands and the options of every command; a command's own options and its full description are in `nb-secrets <command> -h`. There is deliberately no `get`: a value on screen ends up in terminal logs and screen shares (to check a value, compare it with its source with `compare`).

Reading asks for the passphrase (a wrong one is asked again, 3 tries in all). `set` / `delete` read once, then encrypt to the public key, decrypt the result with the private key held in memory and compare it with what they meant to write; only then is the new file moved over the old one, so a failure leaves the original untouched and no `.new` behind. They never ask for a passphrase to write, so nothing but `passwd` can change it.

Every data file of a key pair ends with a verification mark, `# nb-mac=v1:<hex>`: an HMAC-SHA256 of the content above it, with a key derived from the private key (SHA-256 of `nb-secrets mac v1`, a newline and the `AGE-SECRET-KEY` line, used as 64 hex characters). `set`, `delete` and `migrate` write it; every command that reads the file checks it first and stops if it is missing or wrong. A file written by an earlier version has none: check where it came from, then `nb-secrets seal` it once. If you are not sure, delete it, and `set` the values again from your password manager. Old passphrase-only files need no mark.

Once a file has a mark, do not `set` or `delete` it with an earlier version of `nb-secrets`: that version leaves the old mark in the middle of the file, and this one then refuses to read or `seal` it.

### The secrets shell

`run` gives the variables to one command. `shell` widens that to **everything you run until you `exit`**, including package install scripts, editors and AI coding agents started from it. Prefer `run`; when you use `shell`, pass `--only` where you can, exit when the task is done, and do not start tools in it that have no need for the values.

Your shell's startup files run as usual, so an `export` of the same name in them replaces the value from the file.

`NB_SECRETS_ACTIVE` holds the file's name without `.age` / `.env` (characters other than letters, digits, `.`, `_` and `-` become `_`). To show it in a zsh prompt, add this to `~/.zshrc`, after your prompt theme if you use one:

```bash
[[ -n $NB_SECRETS_ACTIVE ]] && PROMPT="(🔐 $NB_SECRETS_ACTIVE) $PROMPT"
```

## 🗂 File format

A secret file is a shell env file, encrypted:

```bash
# deploy credentials
export API_TOKEN='xxxxxxxx'  # updated=2026-11-22
export DB_PASSWORD='yyyyyyyy'
```

- `export NAME=value` or `NAME=value` lines and `#` comments; the content is `source`d, so quote values containing spaces, `$` or `#`.
- `set` appends `# updated=YYYY-MM-DD` to the lines it writes. It is an ordinary comment when sourced; `list` reads it. Lines written by hand have no date (`-`).
- Do not store `PATH`, `HOME`, `SHELL` or `USER` (they would break the command that receives the variables). `set` refuses them; `compare` skips them with a warning.
- Do not keep commented-out old values: they stay encrypted but are still a leak if the file and passphrase ever are.

## ⚠️ Limits

Read this before you trust it:

- **It is not a defence against code already running as you.** A process with your privileges can allocate a pseudo-terminal, read your shell's memory, or watch the process environment of a command or shell started with `run` / `shell`. The terminal requirement and the passphrase stop accidents and casual reads, and they make an unattended read impossible without your passphrase; they do not stop a determined attacker on your account.
- **Values reach the command in its environment.** Anything that can read that process's environment (same user, `ps eww` on some systems, a crash dump) can see them while it runs. With `shell`, that lasts until you `exit`.
- **`age` passphrase mode is only as strong as the passphrase.** Use a long random one from a password manager. It protects the private key file (`<name>.key.age`); whoever has that file can try passphrases offline.
- **The public key is not secret, so each data file carries a verification mark.** Anyone who can write to the directory can encrypt their own `<name>.env.age` to `<name>.pub`. The mark (HMAC-SHA256, keyed from the private key) is what stops it: a file without a good mark is neither listed nor executed. It does **not** detect an older copy of one of your own files put back in place, and it does nothing against someone who has the key file and its passphrase, or who can change the script. Keep the directory private (`doctor` checks the modes).
- **No audit trail, no sharing, no access control.** It is a single-user tool for one machine. For teams use a secrets manager.
- **Values already leaked stay leaked.** Deleting a repository or rewriting history does not un-leak a value that was once pushed: rotate it.

### AI coding agents

Encryption keeps an agent that can read your files from reading the values: without the passphrase it sees ciphertext (plus the file names and the public key). That is enough against an agent that reads files in the course of normal work. It is **not** enough against an agent that runs as you and has been given malicious instructions.

To keep the values out of an agent's reach:

- Do not start an agent inside `nb-secrets shell` or under `run`: it gets the variables in its environment. If an agent wrote the script you are about to `run`, read it first.
- Never give an agent the passphrase (pasted into a chat, written to a file).
- Leave no plaintext copy behind, such as the old shell file or `.env` you migrated from.

What this does not cover:

- **An agent that can write the script you run.** `--install` makes a symlink, so a change in the checkout takes effect on your next command, before any review, and a changed script can capture your passphrase. If agents work on this repository, install from a separate clone that they cannot write.
- **An agent that can write the secrets directory.** It cannot make a file that passes the verification mark, but it can delete files or put an older copy back.
- **Deny rules and sandboxes belong to the agent tool, not to `nb-secrets`.** Rules set for one tool do nothing for another, and a rule that blocks a file-reading tool may not block a script that reads the same file. Prefer a sandbox enforced by the operating system, and deny both reading and writing the secrets directory.

## 🧪 Testing

```bash
test/run.sh
```

Needs `python3` (a small pseudo-terminal helper, `test/pty.py`). Runs the whole suite against test doubles of `age` and `age-keygen` (`test/shim/`: they record the passphrase or public key in the file, they do **not** encrypt) inside a pseudo-terminal, so no real secret and no real passphrase is involved. It covers every command, the refusals (no terminal, wrong passphrase, bad names) and that values never appear in the output.

Cryptography itself is `age`'s. A short manual check against the real `age` is in `test/INTEGRATION.md`; run it after changing how `nb-secrets` calls `age`.

## 🔐 Security

See [SECURITY.md](SECURITY.md) for what is in scope and how to report a vulnerability privately.

## 📄 License

MIT. See [LICENSE](LICENSE).
