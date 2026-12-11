# Proposal: replacing the `/root` layout with a best-practice layout

> **Status: implemented.** The repo, scripts, units and dashboard now use `/opt/ps5-llama`,
> `/var/lib/ps5-llama`, `/var/log/ps5-llama` and run the services as the `ps5llama` user
> (`system/setup-service-user.sh` sets it all up; `system/migrate-root.sh` moves existing `/root`
> installs, leaving symlinks at the old paths). Sections 2–4 remain as rationale; §1 records what
> changed.

This document proposed replacing a layout in which everything lived under `/root` and ran as
root, with best-practice FHS locations, and why.

---

## 1. What changed (before → now)

README sections that used to write to or operate as root:

| Section | Before | Now |
| --- | --- | --- |
| **Part 0, step 1 (First boot)** | `git clone … /root/ps5-linux-tools` | `git clone … /opt/ps5-linux-tools` |
| **Part 0, step 3 (Memory and network tuning)** | `mkdir -p /root/bin && cp bin/ps5-fan bin/ps5-kernel /root/bin/` | copies the tuning files from `system/` into `/etc/` — no `/root/bin` |
| **Setup, intro line** | *"After Part 0, everything lives under `/root`."* | "Nothing lives under `/root`": repo in `/opt/ps5-llama`, data in `/var/lib/ps5-llama`, logs in `/var/log/ps5-llama` |
| **Setup, step 1** | `git clone … /root/ps5-llama`, `mkdir -p /root/bin`, build and run tests from `/root/llm/master` | `git clone … /opt/ps5-llama` + `setup-service-user.sh` (user, dirs, env file, sudoers); build from `/var/lib/ps5-llama/lamacpp` |
| **Setup, step 2** | `MODELS=/mnt/ssd/models …`, symlink into `/root/models` | `MODELS=/mnt/ssd/models …`, symlink into `/var/lib/ps5-llama/models` |
| **Setup, step 3–4** | copy scripts to `/root/bin/run-llama.sh`, `cp dash/… /root/bin/` | run scripts are used in place from `/opt/ps5-llama/bin` (only the Inkling one is copied over `run-llama.sh`); dash files are copied to `/opt/ps5-llama/bin/` |
| **Day to day** | `tail -f /root/logs/llama-server.log`, editing `/root/bin/run-llama.sh`, `ps5-fan` | `tail -f /var/log/ps5-llama/llama-server.log`, editing `/opt/ps5-llama/bin/run-llama.sh`, `ps5-fan` |
| **Troubleshooting, Disk space** | second drive for `/root/models` (symlinked) | second drive for `/var/lib/ps5-llama/models` (symlinked) |

But the problem wasn't only the README. The code hardcoded `/root` too, so changing the docs
alone would have broken everything:

| File | Before | Now |
| --- | --- | --- |
| `bin/build-llama.sh` | build dir, logs, fallback patches path under `/root` | `/var/lib/ps5-llama/lamacpp`, `/var/log/ps5-llama`, `/opt/ps5-llama` |
| `bin/fetch-models.sh` | `D=${MODELS:-/root/models}` | `D=${MODELS:-/var/lib/ps5-llama/models}` |
| `bin/run-llama.sh`, `run-llama-inkling.sh`, `run-llama-inkling-iq3s.sh` | workdir, lib path, model paths under `/root` | `/var/lib/ps5-llama/{build,models}`, `/opt/ps5-llama/bin` |
| `bin/ps5-kernel` | `DEBS=/root/kernel-debs` | `/var/lib/ps5-llama/kernel-debs` |
| `bin/llm-mode`, `bin/ps5-fan` | (paths to run via systemd) | no hardcoded paths (`systemctl`, sysfs; state under `/run/ps5-fan`) |
| `system/systemd/llama-server.service` | `ExecStartPre/ExecStart`, `WorkingDirectory`, `RequiresMountsFor=/root/models`, log paths | FHS paths, `User=ps5llama` |
| `dash/llm-dash.service` | `/root/bin/llm-dash.py` | `/opt/ps5-llama/bin/llm-dash.py`, `User=ps5llama` |
| `dash/llm-dash.py` | log, script, models and bin paths as literals | reads `/etc/default/ps5-llama`, falls back to the FHS paths |
| `bin/wait-gpu` | build dir under `/root` | `/var/lib/ps5-llama/lamacpp` |

---

## 2. Why `/root` is a bad fit here

1. **Everything runs as root, with no isolation.** A single compromised service, a prompt
   injection in a tool call, or a bug in the dashboard gets full control of the console. On a
   device whose only job is serving a model, that's a needless blast radius.
2. **`/root` is a home directory, not a data directory.** It's the one place no backup, no
   standard layout and no `systemd` convention covers. Home directories are also where package
   upgrades, dotfiles and shell rc files live — mixing deployment artifacts in there makes the
   state unpredictable across updates.
3. **Disk pressure is real here.** 32 GB total; the project mixes the repo, build tree, models
   and logs all into one place, which makes the `Disk space` troubleshooting section much more
   necessary than it should be.
4. **Root-owned files break normal ops.** `sudo` becomes the default reflex for every edit,
   `llm-mode`/`ps5-fan` need root for their systemd calls, and the SSH workflow can't use
   key-based login for a non-root user without extra ceremony.
5. **The dashboard writes to it.** `llm-dash.py` invokes `/root/bin/*` scripts over HTTP; a
   path-traversal or command-injection bug in it becomes a root shell. (The key helps, but the
   layout makes it a bigger deal.)

---

## 3. Proposed layout

The principle: **code in standard FHS locations, data under `/var/lib`, config under `/etc`,
logs under `/var/log`, and run the services as a dedicated unprivileged user.**

```plain
/opt/ps5-llama/                 # project checkout (git clone target)
  bin/                          # scripts, invoked as-is
/usr/local/lib/ps5-llama/       # (optional) built llama.cpp, or keep it in /opt/ps5-llama/llm
/var/lib/ps5-llama/models/      # GGUFs (this is *data*, not root's home)
/var/lib/ps5-llama/lamacpp/       # build tree (or keep building inside /opt/ps5-llama)
/var/lib/ps5-llama/kernel-debs/ # downloaded kernel debs
/var/log/ps5-llama/             # llama-server.log, build.log
/etc/ps5-llama/                 # run-script config, if split from code
```

Mapping of today's paths:

| Today | Proposed |
| --- | --- |
| `/root/ps5-linux-tools` | `/opt/ps5-linux-tools` |
| `/root/ps5-llama` | `/opt/ps5-llama` |
| `/root/bin/*` | `/opt/ps5-llama/bin/*`, invoked by absolute path |
| `/root/models` | `/var/lib/ps5-llama/models` |
| `/root/llm/master` | `/var/lib/ps5-llama/lamacpp` (build output is data, not code) |
| `/root/logs` | `/var/log/ps5-llama` |
| `/root/kernel-debs` | `/var/lib/ps5-llama/kernel-debs` |
| `/root/bin/run-llama.sh` etc. | stay scripts, but read paths from env/config, not hardcode |

Why these locations:

- `/opt` is the standard place for self-contained add-on software (FHS). Read-only-ish, owned by
  root, updated deliberately — exactly what the repo checkout is.
- `/var/lib` is where programs put *state and data they manage*. Models and build trees belong
  there, not in a home directory. It's also the conventional target for `rsync`/backup.
- `/var/log` gets the journaling/rotation/logrotate conventions for free.
- `/etc` keeps only configuration and systemd units, which the repo already does correctly
  (`system/` → `/etc/sysctl.d`, `/etc/systemd/system`). The one `/etc`-ish addition would be a
  small config file for path overrides, so users don't edit scripts to move a drive.

---

## 4. Service user

Create a dedicated account:

```bash
useradd --system --no-create-home --shell /usr/sbin/nologin --home-dir /var/lib/ps5-llama ps5llama
```

Then:

- `llama-server.service` gets `User=ps5llama`, `Group=ps5llama`, `WorkingDirectory=/var/lib/ps5-llama/lamacpp`,
  `StateDirectory=ps5-llama` (systemd creates and chowns `/var/lib/ps5-llama` for you), and
  `LogsDirectory` or explicit `/var/log/ps5-llama` paths.
- Ownership after install:

  ```bash
  chown -R ps5llama:ps5llama /var/lib/ps5-llama /var/log/ps5-llama
  ```

- **Fan, kernel and other privileged helpers stay root**, but only through sudoers fragments:

  ```bash
  # /etc/sudoers.d/ps5llama
  ps5llama ALL=(root) NOPASSWD: /opt/ps5-llama/bin/ps5-fan, /opt/ps5-llama/bin/ps5-kernel, /usr/bin/systemctl start llama-server, /usr/bin/systemctl stop llama-server, /usr/bin/systemctl restart llama-server
  ```

  The dashboard calls `sudo /opt/ps5-llama/bin/ps5-fan …` — privileged ops stay explicit and
  auditable rather than "the whole service is root".
- `llm-dash.service` also runs as `ps5llama`; it only needs to read `/var/log/ps5-llama` and call
  the sudoers-limited scripts. Its API key stays in `/etc/default/llm-dash` as it does now.

If you'd rather not introduce a service account at all, a **minimal fallback** is: keep running
as root, but still move everything out of `/root` to the paths above. That fixes problems 1
(partly), 2, 3 and 4 immediately, with far fewer moving parts. The service-account change is the
part that adds real security value, so do it last / optionally.

---

## 5. What must change in the repo

1. **Stop hardcoding paths.** Introduce a single source of truth, e.g. an env file or `--prefix`:
   - `build-llama.sh`, `fetch-models.sh`, run scripts, `ps5-kernel`: use `${PS5LLAMA_DIR:-/opt/ps5-llama}`,
     `${MODELS_DIR:-/var/lib/ps5-llama/models}`, `${LOG_DIR:-/var/log/ps5-llama}`.
   - `llm-dash.py`: read paths from an env file (`/etc/default/ps5-llama`) instead of literals.
   - systemd units: point at the new paths; keep them small (Exec only, no path logic).
2. **`dash/llm-dash.py` shell-out safety.** Since it's now the only web-exposed process, avoid
   `shell=True` and validate the fan/mode arguments it passes to the scripts.
3. **README rewrite.** Update every section in §1: Part 0 step 1 & 3, Setup intro + steps 1–4,
   Day to day, Troubleshooting/Disk space, and add a "Create the `ps5llama` user" step early in
   Setup. Also update the repository-layout tree comments.
4. **Migration note** for existing installs: a one-time script (`system/migrate-root.sh`) that
   moves `/root/*` into the new locations, chowns, and patches the systemd units — since the
   jailbreak dies on every reboot, people reflash more than they upgrade, so a clean path is
   worth offering rather than assuming a migration.
5. **Symlink compatibility (optional, nice touch).** Keep `/root/models → /var/lib/ps5-llama/models`
   so muscle memory and old commands keep working during transition.

---

## 6. Suggested order of work

1. Add path variables to the scripts (no behavior change when unset defaults match today).
2. Update systemd units + add `User=ps5llama` / `sudoers` fragment.
3. Rewrite the README sections.
4. Optional: migration script + `/root` compat symlinks.

Each step is independently reviewable, and steps 1–2 can land without touching the docs.
