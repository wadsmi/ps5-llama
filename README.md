# ps5-llama

**A jailbroken PlayStation 5 as an LLM server: Qwen4-35B-A3B at the full 262K context, or
Inkling-2-Mini with vision.** `llama-server` is the API, a small dashboard shows what the console
is doing, and everything else that would take memory from the model is gone.

<p align="center">
  <img src="docs/screenshots/overview.png" alt="The dashboard: temperature, fan, llama.cpp on/off, memory, disks, services and graphs" width="49%">
  <img src="docs/screenshots/inference.png" alt="The Inference tab: live state, request speeds and the layer map" width="49%">
</p>
<p align="center"><sub>The dashboard (<code>llm-dash</code>, port 80).</sub></p>

> [!WARNING]
> **You do all of this entirely at your own risk and liability.**
>
> - **Jailbreaking.** Running Linux needs a jailbroken PS5. That may void your warranty, breach
>   the console's terms of use, and get the console or your account banned from PlayStation
>   Network. It can also leave the console unusable if something goes wrong. Nothing here is
>   permanent: every reboot drops the jailbreak and needs a manual re-run.
> - **Heat.** LLM inference holds the GPU, memory and CPU at full load for minutes or hours at a
>   time. That is a different kind of load from gaming, and it **may generate more heat than the
>   console was designed to handle**.
>   - Give the console plenty of free air on all sides, and don't enclose it.
>   - Consider extra cooling, such as a desk fan or a cooling stand.
>   - Keep fan control on (`ps5fan.service`, below) and check temperatures under load.
>   - Don't leave it running unattended until you know how hot it gets in your room.
> - **No support.** This is a hobby project, shared as-is. See [Warranty](#warranty).

---

## Contents

- [What you get](#what-you-get)
- [What you need](#what-you-need)
- [How it works](#how-it-works)
- [Part 0: Ubuntu on the PS5, debloated](#part-0-ubuntu-on-the-ps5-debloated)
- [Part 1: Setup](#part-1-setup)
- [Day to day](#day-to-day)
- [Troubleshooting](#troubleshooting)
- [Repository layout](#repository-layout)
- [Credits](#credits)
- [Warranty](#warranty) · [License](#license) · [Coffee](#coffee)

---

## What you get

Pick one model; the console holds one at a time.

| | Qwen4-35B-A3B (default) | Inkling-2-Mini |
| --- | --- | --- |
| Quant, files | unsloth UD-IQ2_XXS, 23.4 GB | unsloth UD-IQ2_XXS, 8.5 GB + 0.6 GB vision |
| Context | 262,144, text only | 262,144 with vision |
| Generation, short prompt | ~64 tok/s | ~44 tok/s |
| Agentic coding (7 repo tasks with hidden tests, 3 runs) | **20/21**, 4.6 min a task (and 7/7 with the final flags) | 18/21, 10.5 min a task |
| Run script | [`run-llama.sh`](bin/run-llama.sh) | [`run-llama-inkling.sh`](bin/run-llama-inkling.sh) |

Qwen4 is the stronger and faster model, so it's the default. Take Inkling when you need images.
Inkling also comes as ISTA-DASLab's GSQ-RCO IQ3_S, the better quant of it (19/21 on the same
tasks, and it passed every check of a small quality set that UD-IQ2_XXS fails), at 128K text only
or 64K with vision: [`run-llama-inkling-iq3s.sh`](bin/run-llama-inkling-iq3s.sh).

### Qwen4-35B-A3B

[Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) (35B parameters, 3B active per token)
at unsloth's UD-IQ2_XXS quant, at 262,144 tokens of q4_0 KV. Measured on the console, 2026-12-07
(llama.cpp 8387d233a with the two [patches](patches)):

| Prompt | Prompt read | Generation | Recall (4 facts spread through the prompt) |
| --- | --- | --- | --- |
| short (rewriting a 190-line file with a rename) | 395 tok/s | 64 tok/s, output exact | — |
| short (new text) | — | 64 tok/s | — |
| 217K tokens | 207 tok/s (17.5 min) | **36 tok/s** | 3/4 |

In the long-prompt recall, the fourth question asked which file came third in the prompt. Qwen4
named the wrong one, then listed the first three files in the right order. Inkling scored 4/4 on
the same test, but at 21 tok/s.

**Agentic coding** (7 small repo tasks: the model reads, edits and tests the code through tool calls,
then hidden tests check the result):

- **These exact flags:** 7/7 on 2026-12-07, with no memory trouble. 4.9 min and 14.4K generated
  tokens a task; the deepest context was 49K. One malformed tool call and one failed edit, both
  recovered.
- **Earlier runs:** at 128K and `-ub 512`, 20/21 over three runs. Inkling UD-IQ2_XXS scored 18/21
  at 10.5 min a task, and Inkling IQ3_S scored 19/21.

- **How 23 GB runs on a 16 GB console:** the second of its two files is a single 11.5 GB per-layer
  embedding table. llama.cpp maps it and reads the rows each token needs from disk (`-lzm on`),
  so it never has to fit in memory. The layers themselves don't fit the 8 GiB VRAM carve-out
  either: `GGML_VK_ALLOW_SYSMEM_FALLBACK=1` lets them spill into GTT, the system RAM the GPU maps,
  and the GPU still does all the math. Experts on the CPU instead run about 5x slower.
- **Text only at 262K:** the vision projector doesn't fit beside 262K (about 0.5 GB short). With
  ggml-org's Q8_0 projector and `-ub 128` it read pictures but ran out of memory at ~50K of
  context. For images, use Inkling.
- **Thinking** is on by default. Per request: `"chat_template_kwargs": {"reasoning_effort": "low"}`
  (`low`, `high` or `xhigh`), or `{"enable_thinking": false}` to turn it off. Other effort names
  are rejected with an HTTP 500 by the chat template.
- **Memory is the tight spot.** Two flags are required:
  - **`-ub 256`:** with `-ub 512` the console ran out of memory 45K to 123K tokens into a long
    prompt. VRAM fills up as the context grows, the GPU driver then moves buffers out to system
    RAM, and the kernel kills llama-server. At 256, ~45 MB of VRAM was still free at 217K. Short
    prompts read ~10% slower (395 instead of 443 tok/s).
  - **`--ctx-checkpoints 1`:** the default number of recurrent-state checkpoints ran the console
    out of memory too.

### Inkling-2-Mini with vision

[Inkling-2-Mini](https://huggingface.co/thinkingmachines/Inkling-2-Mini) (26.4B parameters, 3.4B
active per token, natively multimodal) at unsloth's UD-IQ2_XXS quant (8.5 GB), with its F16 vision
projector, at 262,144 tokens of q4_0 KV. Measured on the console, 2026-11-23:

| Prompt | Prompt read | Generation | Recall (4 facts spread through the prompt) |
| --- | --- | --- | --- |
| short | 118–142 tok/s | 34–35 tok/s | — |
| 123K tokens | 141 tok/s | 19.5 tok/s | 4/4 |
| 241K tokens | 96 tok/s | 13.7 tok/s | 4/4 |
| 259K tokens (99% of the context) | 91 tok/s | 13.2 tok/s | 4/4 |

- **Newer builds are faster at depth:** on 2026-12-03 (llama.cpp ff37ac728, Mesa 26.3.1, kernel
  build da36fbe) a 244K-token recall got 4/4 at 100 tok/s prompt read and **21.4 tok/s**
  generation (13.4 on the previous build). llama-bench: generation 44.4 tok/s (was 42.5), and
  38.6 at 32K of context (was 32.8).
- **Faster edits (n-gram drafting):** `--spec-type ngram-mod` guesses the next tokens from text
  already in the conversation and checks them in one batch; the model still decides every token,
  so quality is unchanged. Rewriting a 190-line Python file with a rename ran at 59 tok/s instead of ~35, with 87%
  of the guesses accepted; new text runs at the usual speed. A 245K-token recall with it on still
  got 4/4 (94 tok/s prompt read, 13.6 tok/s generation), and it uses no extra memory.
- **Vision:** a generated bar chart was read correctly in full (title, each bar's value and colour,
  the tallest bar, a ticket code) in 6 s; the image itself was encoded in 0.7 s.
- **Long prompts take a while:** the 259K-token prompt took 47 minutes to read. Later turns of the
  same conversation reuse the cache and only read what's new.
- **Memory:** with vision at 262K and `-ub 512`, ~1 GB of RAM is free after loading; the 259K
  prompt then used ~600 MB of it.
- **Quality checks:** a coding task (merging intervals) passed its tests, a C++ bug hunt found every
  bug, and tool calls work. A harder coding task at `reasoning_effort: medium` spent its whole
  6,000-token budget thinking, so give hard tasks room.

**llama.cpp, two patches** ([`patches/`](patches)), on master 8387d233a; see
[`build-llama.sh`](bin/build-llama.sh):

- **01, ours:** caps a flash-attention scratch buffer that otherwise grows with the context.
- **02, upstream Vulkan PRs that aren't merged yet:** fused MoE expert kernels and several
  smaller fusions that speed up Qwen4 (#33745, #33170, #33287, #33286, #33488, and Qwen4's
  sigmoid gate).

Inkling needs nothing extra any more. Its attention adds a relative-position bias; without a GPU
kernel for it, llama.cpp materialises that bias, which costs a 3.4 GB compute buffer at 32K and
rules out 262K. PR #32740 computes it inside flash attention instead (242 MB at 32K on Vulkan), and
upstream now has all of it, Vulkan kernel and q4_0/q8_0 KV included (#32740, #33053, #32898, #33178).

## What you need

- **A PS5 that can be jailbroken.** This guide was written on firmware **13.60**, and the loader
  it uses is built for exactly that firmware ([Part 0](#0-boot-linux)). Don't update a console you
  want to use for this: newer firmware can close the exploit.
- **A USB SSD or drive** for Ubuntu and the model: 32 GB at minimum. That holds Qwen4 with ~1.5 GB
  to spare, or Inkling with room left over (see [disk space](#disk-space)).
- **A PC on the same LAN** to host the jailbreak page, flash the drive and SSH in.
- **Cooling.** Read the [warning](#ps5-llama) above.

## How it works

```
   clients (OpenAI API, no key)                browser
                 |                                 |
       <console>:1234  llama-server        <console>:80  llm-dash
         Qwen4-35B-A3B, 262K q4_0 KV (or Inkling-2-Mini + vision projector)
```

- **Memory.** Linux on a PS5 sees ~7 GB of ordinary RAM, plus the GPU's memory: an 8 GiB VRAM
  carve-out and GTT, from the same 16 GB pool. The model's layers and its KV cache sit in GPU
  memory. Inkling reads nothing from disk at inference time. Qwen4 reads rows of its per-layer
  embedding table from disk as it goes, so its model files belong on the console's own drive, not
  on a network share.
- **Why 262K fits.** Inkling: only 8 of its layers keep a full-length KV cache; the rest use a
  1,024-token sliding window. Qwen4: 30 of its 41 layers are recurrent, with a fixed-size state
  instead of a KV cache.

---

## Part 0: Ubuntu on the PS5, debloated

### 0. Boot Linux

We used the [ps5-linux](https://github.com/ps5-linux) project's **Ubuntu 26.04 image**
(`ps5-ubuntu2604.img.xz` from [ps5-linux-image releases](https://github.com/ps5-linux/ps5-linux-image/releases);
kernel 7.1.7). The loader payload came from the **soniciso1 fork**
([soniciso1/ps5-linux-loader, release v13.60](https://github.com/soniciso1/ps5-linux-loader/releases/tag/v13.60);
205,592 bytes, md5 `0ea76658376b0743ba4f28a390bfe4e0`).

> [!NOTE]
> **Which loader?** On firmware 13.60, the upstream loader we tried (v2.5) died with
> `SIGILL / privileged instruction fault` in its GPU-arm path. The soniciso1 13.60 build armed
> correctly and boots Linux: the log shows `Retail console detected` and
> `Finished preparation. Going to rest mode in 5 seconds.` If your firmware differs, check the
> ps5-linux project and its forks for a loader that matches it.

**Console settings, once:**

1. `Settings → System → Power Saving → Features Available in Rest Mode → Supply Power to USB Ports`:
   **Always**.
2. `Settings → HDMI → Enable HDMI Device Link`: **off**.
3. Plug the drive into the **front-bottom USB-C port** or a **rear USB-A port**, not the
   front-top USB 2.0 port.

**Flash the drive:**

1. Write the image with [balenaEtcher](https://etcher.balena.io/) (or `dd`).

**Every boot:**

1. **Power-cycle the console** (a full shutdown, not rest mode).
2. Run your jailbreak in the console's browser until an ELF loader listens on port 9021.
3. Send **only** the loader ELF: `nc <console-ip> 9021 < ps5-linux-loader.elf` or similar.
   - Don't load anything else in that session (kstuff, etaHEN, ShadowMountPlus, an FTP server…).
     A session with other payloads loaded makes the loader freeze instead of suspending.
4. The LED blinks orange, then turns **steady orange**. Press the power button. A **white LED**
   means Linux is booting.

### 1. First boot

Set up SSH and work from your PC from here on.
`openssh-server` is installed per default, if not run

```sh
apt install openssh-server
```

Copy your ssh key from your `local machine` to your `ubuntu linux (ps5)`

```sh
export PS5_USER=ps5_ubuntu_user
export PS5_IP=10.x.x.x
ssh-copy-id -i ~/.ssh/id_ed25519.pub $PS5_USER$@$PS5_IP
ssh $PS5_USER@$PS5_IP
```

Get root user:

```sh
sudo su
```

Boot Linux and edit two files on the image's FAT boot partition:

- `/boot/efi/vram.txt`: `0x200000000` (an 8 GiB VRAM carve-out). The valid sizes are 256 MB up to 12 GB.

  ```sh
    echo "0x200000000" > /boot/efi/vram.txt
  ```

- `/boot/efi/cmdline.txt`: append `ttm.pages_limit=4063232`. That is 15.5 GiB of GTT in 4 KiB pages; the
     default cap is lower, and the GPU reads GTT as fast as the carve-out.

  Creates a backup and appends ttm.pages_limit

  ```sh
  sed -i.bak '$ s/$/ ttm.pages_limit=4063232/' /boot/efi/cmdline.txt
  ```

   A complete `cmdline.txt` line looks like this:

   ```conf
   root=LABEL=ubuntu2604 rw rootwait console=ttyTitania0 console=tty0 video=DP-1:1920x1080@60 mitigations=off idle=halt preempt=full ttm.pages_limit=4063232
   ```

The console boots the ps5-linux kernel from the boot partition: don't let apt replace it

```sh
apt-mark hold linux-ps5 linux-generic linux-image-generic linux-headers-generic \
  linux-generic-hwe-26.04 linux-image-generic-hwe-26.04 linux-headers-generic-hwe-26.04

# newer Mesa (RADV) than Ubuntu ships
add-apt-repository ppa:kisak/kisak-mesa && apt update && apt -y upgrade

```

Fan control and boost clocks (CPU 3.5 GHz, GPU 2.23 GHz): always run the boost with fan.
To install fan control and boost, clone ps5-linux-tools and run install

```sh
git clone https://github.com/ps5-linux/ps5-linux-tools /opt/ps5-linux-tools
cd /opt/ps5-linux-tools && make && ./install.sh   # installs and enables ps5fan + ps5boost
```

### 2. Debloat

The image is a full Ubuntu desktop. On a console with ~7 GB of RAM, every MB the desktop holds
is a MB the model doesn't get, and a 32 GB drive has no room to spare either. These are the exact
commands we ran, in this order.

```bash
# office suite, CJK/emoji fonts, input methods
apt purge -y libreoffice libreoffice-core libreoffice-common libreoffice-writer libreoffice-calc \
  libreoffice-impress libreoffice-math libreoffice-style-yaru libreoffice-gnome libreoffice-help-en-us fonts-opensymbol
apt purge -y fonts-noto-cjk fonts-noto-color-emoji ibus ibus-data ibus-libpinyin ibus-gtk3 ibus-gtk4

# snapd. This also removes firefox (a snap), ubuntu-desktop, gdm3 and gnome-shell: the whole
# graphical desktop goes with it.
apt purge -y snapd gir1.2-snapd-2 ubuntu-wallpapers-resolute

# speech, firmware for hardware the PS5 doesn't have, the boot splash, desktop apps, power daemons
apt purge -y speech-dispatcher espeak-ng espeak-ng-data python3-pyaudio python-babel-localedata
apt purge -y firmware-sof-signed linux-firmware-nvidia-graphics linux-firmware-intel-wireless \
  linux-firmware-qualcomm-misc linux-firmware-qualcomm-wireless linux-firmware-mellanox-spectrum linux-firmware-marvell-prestera
apt purge -y plymouth gnome-calculator gnome-calendar gnome-characters gnome-clocks gnome-font-viewer \
  gnome-logs gnome-disk-utility gnome-initial-setup gnome-online-accounts gnome-remote-desktop
apt purge -y power-profiles-daemon switcheroo-control rtkit
apt purge -y fwupd fwupd-signed modemmanager restic aspell aspell-en cracklib-runtime

# audio and printing: the console has neither
apt purge -y pipewire-audio wireplumber pulseaudio cups-daemon legacy-printer-app \
  libpappl-retrofit1 libpappl1t64

# everything the above left orphaned (several hundred packages)
apt autoremove --purge -y

# autoremove takes firmware the PS5 *does* need: put it back
apt install -y linux-firmware-mediatek linux-firmware-amd-graphics

# boot to a console, not a display manager
systemctl set-default multi-user.target
```

> [!IMPORTANT]
> **Don't skip the firmware line.** `linux-firmware-amd-graphics` is the GPU's firmware.
> `linux-firmware-mediatek` covers the MediaTek Bluetooth chip (`btmtk`). The NXP Wi-Fi firmware
> is staged separately by the image's `ps5-stage-firmware.service`. Reinstall both packages
> **before** you reboot.

### 3. Memory, fan and network tuning

The files are in [`system/`](system). Copy them on the console, from the repo's root.
ps5-fan and ps5-kernel live in the repo's bin/; they're used from Temperatures and kernel updates,
and Setup only puts bin/ on PATH.

```bash
cd /opt/ps5-llama
cp system/sysctl.d/*.conf /etc/sysctl.d/          # min_free_kbytes, BBR, ARP (see the comments)
cp system/modules-load.d/bbr.conf /etc/modules-load.d/
cp system/zram-generator.conf /etc/systemd/       # compressed swap, half of RAM, zstd
cp system/udev/90-ps5-gpufreq.rules /etc/udev/rules.d/   # GPU at its top clock (kernel 7.3), see kernel updates below
mkdir -p /etc/systemd/system/ps5-stage-firmware.service.d   # boot ordering fix, see below
cp system/systemd/ps5-stage-firmware.service.d/ordering.conf /etc/systemd/system/ps5-stage-firmware.service.d/
mkdir -p /etc/systemd/system/ps5fan.service.d   # ps5_control --fan only on kernel 7.1, see Temperatures
cp system/systemd/ps5fan.service.d/kernel-7.1-only.conf /etc/systemd/system/ps5fan.service.d/
systemctl daemon-reload
modprobe tcp_bbr && sysctl --system
udevadm trigger -s devfreq -c add   # applies the GPU governor now; no-op on kernel 7.1
```

Increase the temperature target 87 > 90 degree, to lower the fan curve and get an quiter fan.
Watch the temperature with the dashboard or ps5-fan on terminal if it gets to hot.
Set back if you encounter problems

```sh
sudo tee /etc/systemd/system/ps5-fan-target.service >/dev/null <<'EOF'
[Unit]
Description=PS5 fan curve target override
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/opt/ps5-llama/bin/ps5-fan target 90
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now ps5-fan-target.service
```

- **`90-llm-memory.conf`** keeps 128 MiB free for the kernel, networking and sshd when GPU
  allocations fill RAM.
- **`91-llm-net.conf`**: BBR + fq, and no slow start after idle. The PS5's NIC drops packets
  on receive. Cubic halves its window at every drop; BBR doesn't. It roughly doubles LAN
  throughput, which shows when copying model files to the console.
- **`92-llm-arp.conf`**: only needed if a console has ethernet *and* Wi-Fi in the same subnet.
  See [ARP flux](#two-nics-in-one-subnet-arp-flux).
- **`oom.conf`** is a systemd drop-in for the llama-server unit ([Setup](#setup), step 4). Pinned GPU memory can't be
  swapped, so running out makes the kernel thrash for minutes instead of killing anything. This
  has systemd-oomd kill the model server first instead.
- **`ps5-stage-firmware.service.d/ordering.conf`** makes the files above apply at boot. Without
  it they may not. The image's `ps5-stage-firmware.service` (Wi-Fi firmware, from the `linux-ps5`
  package) runs before `systemd-modules-load` but, as a normal service, after `sysinit.target`,
  and that's an ordering cycle. To break it, systemd drops the start jobs for
  `systemd-modules-load`, and on some boots also `systemd-sysctl` and `apparmor` (it varies), so
  `/etc/sysctl.d` and `/etc/modules-load.d` aren't applied and no AppArmor profiles are loaded.
  The `sysctl --system` above hides this until the next reboot. The drop-in turns it into an
  early-boot unit. Upstream fixed it on 2026-11-08
  ([ps5-linux-image#49](https://github.com/ps5-linux/ps5-linux-image/pull/49)). Images built
  before then, such as `linux-ps5` 7.1.7, still need the drop-in. On a fixed image, and with
  the `linux-ps5` 7.3.3 package (step 4), which ships the fixed unit, it changes nothing. To check, `systemd-analyze verify multi-user.target` should print no
  "ordering cycle" lines. After a reboot, `journalctl -b | grep "ordering cycle"` should be
  empty and `systemctl is-active systemd-sysctl apparmor` should print `active` twice.
  `systemd-modules-load` may then show `failed`. That's because cups-filters'
  `/etc/modules-load.d/cups-filters.conf` lists `lp` and `ppdev`, which the PS5 kernel doesn't
  have. It's harmless: the remaining modules, `tcp_bbr` among them, still load.

### 4. Reboot

1. Reboot with `poweroff`,
2. re-jailbreak,
3. boot linux and
4. check `free -m`: the desktop's memory is now free for the model.

```sh
export PS5_USER=ps5_ubuntu_user
export PS5_IP=10.x.x.x
```

```
ssh $PS5_USER@$PS5_IP
```

### 5. Kernel updates, without reflashing

ps5-linux publishes each kernel as a `linux-ps5` deb on the
[ps5-linux-patches releases](https://github.com/ps5-linux/ps5-linux-patches/releases), so a new
kernel doesn't need a new image. [`ps5-kernel`](bin/ps5-kernel) installs one pinned
release, currently **7.3.3** (`kernel-7.3.3-da36fbe`; the script checks the deb's SHA-256), in
place of the running one. ps5-linux also rebuilds a version with new patches; `ps5-kernel` records
which build it installed, so a newer build of the running version installs in place:

```bash
ps5-kernel install    # install 7.3.3; the next jailbreak boots it
ps5-kernel try        # soft reboot (kexec) into it now: no jailbreak needed
ps5-kernel            # running kernel, package, what the next jailbreak boots
```

Needs 600 MB free on `/`. Kernels only move forward: never soft reboot into an older kernel. Its
Wi-Fi driver may not take over the IW620 chip a newer kernel left running, and then
`wpa_supplicant` hangs holding the kernel's network lock, with NetworkManager and every new SSH
session stuck behind it until a power cycle.

Why not just `dpkg -i`:

- The postinst takes the most recently changed directory in `/lib/modules` as the new kernel,
  but dpkg deletes the old kernel's files after unpacking the new ones. `ps5-kernel` unpacks,
  marks the new directory, and only then configures.
- The image holds `linux-ps5`. `ps5-kernel` installs anyway, then holds it again.

What 7.3.3 changed, tested on 2026-11-15 with an earlier Qwen3.8-27B setup:

- **Speed:** the same as 7.1.7 with the same build: pp512 158.9 vs 158.6 t/s, pp4096 152.2
  vs 152.2, tg128 21.26 vs 21.24, and llama-server with MTP 24.1 vs 24.1 t/s. Greedy output was
  identical.
- **Fan:** the kernel drives the fan itself, from a curve. `ps5-fan` and the dashboard handle
  both kernels (see [Temperatures](#temperatures)).
- **GPU clock:** the `ps5-gpufreq` devfreq device (500-2230 MHz) defaults to `simple_ondemand`,
  which samples load every 50 ms and reads a GPU that waits between short bursts as idle: in one
  test decode spent ~60% of the time below 2230 MHz (40% at 500) and ran 9.5 t/s instead of 16.8. [`90-ps5-gpufreq.rules`](system/udev/90-ps5-gpufreq.rules)
  sets the `performance` governor, which holds 2230 MHz, idle included (7.1 had a fixed 2000).
  It still throttles from 85 °C on (`ps5_gpufreq.temp_limit`, 50-95), which the benchmarks didn't
  reach (about 72 °C). GPU load, temperature and clock also show up in the amdgpu hwmon.
- **GPU memory:** VRAM is the same 8 GiB. GTT, the system RAM the GPU can map, is now capped
  at the console's RAM (6.7 GiB) instead of `ttm.pages_limit`'s 15.5 GiB, so Vulkan reports
  15 GiB in all instead of 24. The same models and context sizes load as before.
- **Clock:** the RTC driver reads the time from the console's counter plus a correction Sony
  keeps in NVS, and saves a new correction once NTP has synced. Both 7.3.3 boots
  started 49 minutes fast and saved the same −2972 s correction. The jailbreak in between seems
  to have put Sony's value back. `ps5_rtc.write=0` in `/boot/efi/cmdline.txt` stops the writes.
  The clock is then wrong until NTP, as on 7.1.7. 7.1.7 ignores the option.
- **Fixes:** GPU hangs, panics and power-off; per-queue GPU reset without falling back to a full
  reset (which the PS5 can't do).
- **Boot ordering:** the package's `ps5-stage-firmware.service` has the fix from step 3.

---

## Part 1: Setup

Nothing lives under `/root`: the repo and its scripts under `/opt/ps5-llama`, models and the
llama.cpp build under `/var/lib/ps5-llama`, logs under `/var/log/ps5-llama`. The services run as
the unprivileged `ps5llama` user, and `/etc/default/ps5-llama` (template: `system/ps5-llama.env`)
holds every path, so moving the stack is one edit. Step 1 sets all of that up.

1. **Clone the repo and set up the service user:**

Get Root

  ```sh
  sudo su
  ```

  Clone this repo:

  ```sh
  git clone https://github.com/wadsmi/ps5-llama /opt/ps5-llama
  ```

  Create the service user for llama.ccp, it will run llama.cpp with restricted permissions

  ```sh
  /opt/ps5-llama/system/setup-service-user.sh
  ```

  The script creates the `ps5llama` user, its directories, `/etc/default/ps5-llama` and the
  sudoers fragment the dashboard's buttons go through (fan, llama.cpp on/off, kernel updates);
  it is idempotent, so re-run it after changing paths. The repo's `bin/` *is* the scripts'
  home (`/opt/ps5-llama/bin`), so nothing needs copying.

  > [!NOTE]
  > **Kernel.** Install kernel 7.3.3 with `ps5-kernel install` ([Part 0 step 4](#4-kernel-updates-without-reflashing))
  > early: the GPU governor rule from Part 0 step 3, and the fan and GPU sensors under
  > [Temperatures](#temperatures), target it. `ps5-kernel try` switches now; otherwise the next
  > jailbreak boots it.

1. **Build llama.cpp** with the patches (Vulkan).

  Install build tools (`build-essential`, `cmake`, `libvulkan-dev`, `glslc`, …):

  ```sh
  apt install -y zlib1g-dev git build-essential cmake libvulkan-dev glslc spirv-headers \
  mesa-vulkan-drivers vulkan-tools
  ```

  Build llama.cpp with patches

  ```bash
  #$git config --global --add safe.directory /var/lib/ps5-llama/lamacpp

  sudo chown -R "$USER":"ps5llama" /var/lib/ps5-llama/lamacpp
  /opt/ps5-llama/bin/build-llama.sh
  cd /var/lib/ps5-llama/lamacpp && LD_LIBRARY_PATH=bin build/bin/test-backend-ops -b Vulkan0 -o FLASH_ATTN_EXT
  ```

  flash attention on this GPU, Inkling's bias included: ends with "2/2 backends passed"
  the same with -o MUL_MAT_ID and -o TOPK_MOE checks the MoE kernels from patch 02

1. **Fetch a model** (checksummed). `MODEL` picks which; the run script must match it (step 4):

   ```bash
   /opt/ps5-llama/bin/fetch-models.sh                        # Qwen4-35B-A3B, 23.4 GB
   MODEL=inkling /opt/ps5-llama/bin/fetch-models.sh          # Inkling-2-Mini + vision projector, 9.1 GB
   MODEL=inkling-iq3s /opt/ps5-llama/bin/fetch-models.sh     # Inkling-2-Mini GSQ-RCO IQ3_S, 11.4 GB
   ```

   Keep Qwen4 on the console's own drive: it reads from its second file while it generates.
   Inkling can live on a second drive: run `MODELS=/mnt/ssd/models /opt/ps5-llama/bin/fetch-models.sh`,
   then symlink the files into `/var/lib/ps5-llama/models`. An NTFS SSD mounts with the kernel's `ntfs3` driver:
   `UUID=<uuid> /mnt/ssd ntfs3 noatime,uid=0,gid=0,nofail,x-systemd.device-timeout=10s 0 0`.
   `ntfs3` refuses a drive Windows didn't shut down cleanly; with the models on it the server then
   can't start, so run `chkdsk /f` on it from Windows if the mount fails.
2. **Pick the run script, install the service and start it.** `/opt/ps5-llama/bin/run-llama.sh`
   is Qwen4. For Inkling, copy its script over it first:

   ```bash
   cp /opt/ps5-llama/bin/run-llama-inkling.sh /opt/ps5-llama/bin/run-llama.sh   # or run-llama-inkling-iq3s.sh
   ```

   The service starts at boot from then on, and loading takes one to two minutes.

   ```bash
   cp /opt/ps5-llama/system/systemd/llama-server.service /etc/systemd/system/
   mkdir -p /etc/systemd/system/llama-server.service.d && cp /opt/ps5-llama/system/systemd/oom.conf /etc/systemd/system/llama-server.service.d/
   systemctl daemon-reload && systemctl enable --now llama-server
   ```

   The OpenAI-compatible API is then at `http://<console>:1234/v1`, with `qwen4` (or
   `inkling-2-mini`) as the model name and no API key: anyone on the LAN can use it. With Inkling,
   images go in as `image_url` parts, as with any OpenAI vision model. llama.cpp's web UI is at
   `http://<console>:1234`.
3. **Install the dashboard.**

   ```bash
   cp /opt/ps5-llama/dash/llm-dash.py /opt/ps5-llama/dash/llm-dash.html /opt/ps5-llama/bin/
   cp /opt/ps5-llama/dash/llm-dash.service /etc/systemd/system/
   echo "LLM_DASH_KEY=$(openssl rand -hex 16)" > /etc/default/llm-dash && chmod 600 /etc/default/llm-dash
   systemctl daemon-reload && systemctl enable --now llm-dash      # http://<console>/ and :50080
   ```

   Its buttons (fan, llama.cpp on/off) ask once for that key. It listens on both `:80` and
   `:50080` (the script's `PORT` default).

The run scripts hold the model flags, each explained there.

## Day to day

```bash
llm-mode on|off|status                  # start / stop llama-server
tail -f /var/log/ps5-llama/llama-server.log   # every request's prompt and generation speed
ps5-fan                                 # temperature and fan (see Temperatures)
```

The scripts live in `/opt/ps5-llama/bin`; add it to your PATH once (`export PATH=$PATH:/opt/ps5-llama/bin`,
or the setup script's `/etc/profile.d/ps5-llama.sh` if you installed it) to type them bare.

- **Reasoning effort** is set per request with `"chat_template_kwargs": {"reasoning_effort": "low"}`.
  The levels differ by model:
  - **Qwen4:** `low`, `high` and `xhigh`; `{"enable_thinking": false}` turns thinking off. Any
    other name makes the chat template fail with an HTTP 500.
  - **Inkling:** `none`, `minimal`, `low`, `medium`, `high` and `max`; without one the template
    thinks at `high`.
- **Switching models:** fetch the other model ([Setup](#setup), step 3; delete the old files
  first if the drive is 32 GB), copy its run script over `/opt/ps5-llama/bin/run-llama.sh`, then
  `systemctl restart llama-server`. The service and the dashboard follow whatever that script runs.
- **More headroom (Inkling):** change `-ub 512` to `-ub 256` in `/opt/ps5-llama/bin/run-llama.sh` for
  ~850 MB more free RAM. Prompts then read in somewhat slower. Then
  `systemctl restart llama-server`. Qwen4's script already uses `-ub 256`.
- **Rebuilding** (new patches or a new llama.cpp commit): `llm-mode off`, `build-llama.sh`,
  `llm-mode on`. The build needs the memory the server holds.

---

## Troubleshooting

### Debug

Run llama.cpp service and watch the logs

```
tail -f /var/log/ps5-llama/llama-server.log
```

### Reboots

- **Any reboot drops the jailbreak,** including `systemctl reboot`. Someone has to re-run it at
  the console. Plan maintenance around that.
- **A soft reboot keeps it.** `ps5-kernel try`, like the image's `/boot/efi/kexec.sh`,
  restarts Linux with kexec, without going back to the PS5's firmware. Into a newer kernel, SSH
  was back after about 40 s. Into the same kernel it takes
  about 25 s, which makes it a quick way to pick up a glibc or Mesa update. Never into an older
  kernel (see [step 4](#4-kernel-updates-without-reflashing)).

#### Two NICs in one subnet: ARP flux
Ethernet and Wi-Fi both get addresses in your LAN. By default Linux answers ARP for any of its
addresses on any interface. The router can then learn the wrong MAC for an address, and
NetworkManager reports address conflicts. `92-llm-arp.conf` fixes it.

- **Check the route:** `ip route get <a LAN client>` should say `dev enp64s0f2` (ethernet).

#### Disk space
A 32 GB drive fits the debloated Ubuntu, the build and one model:

- **Qwen4** (23.4 GB) leaves ~1.5 GB free. Nothing else fits beside it, and the build needs about
  1 GB, so run `apt clean` and `journalctl --vacuum-size=100M` before rebuilding.
- **Inkling** (9.1 GB, or 11.4 GB for IQ3_S) leaves room to spare. A second drive for
  `/var/lib/ps5-llama/models` (symlinked) works too; NTFS works (`ntfs3`, see [Setup](#setup), step 3).

#### Out of memory
Pinned GPU memory can't be swapped. `oom.conf` has systemd-oomd kill llama-server first under
sustained memory pressure, so SSH stays reachable. A sudden spike gets the kernel's own OOM
killer instead, and systemd restarts the server. With Inkling at 262K, switch to `-ub 256` (see
[Day to day](#day-to-day)). With Qwen4, keep `-ub 256` and `--ctx-checkpoints 1`, and don't add
its vision projector at 262K.

#### Temperatures
`cat /sys/class/hwmon/hwmon*/temp1_input` gives the CPU temperature in millidegrees (`k10temp`).
On kernel 7.1 Linux sees no GPU temperature and no fan speed. 7.3 adds the GPU's sensors and the
fan's duty.
On 7.1, keep `ps5fan.service` enabled whenever `ps5boost.service` is: boost without the fan is
asking for trouble. On 7.3 the kernel runs the fan, so `ps5fan.service` has nothing to do.

How the fan is controlled depends on the kernel. [`ps5-fan`](bin/ps5-fan) handles both,
and the dashboard's fan buttons call it:

```bash
ps5-fan                 # chip temperature, target, mode, boost (on 7.3 also the duty and the curve)
ps5-fan target 80       # spin up sooner and harder
ps5-fan max             # full speed
ps5-fan auto            # back to automatic and the target the console booted with
ps5-fan pwm 150         # 7.3 only: a fixed duty, 0-255
```

- **Kernel 7.1:** the console's fan controller holds the chip at a target temperature, 91 °C
  after `ps5_control --fan on` (`ps5fan.service`). That's why the fan stays quiet under load.
  Every mode change resets the target. `ps5_control --fan max` alone only sets it to 86 °C, so
  `ps5-fan max` also sets 50 °C. Targets go from 0 to 100 °C. Linux can't set a fixed speed.
- **Kernel 7.3:** the kernel drives the fan from a curve on the SoC sensor. The fan runs at 10 %
  at 50 °C and full speed at 87 °C, stops below 45 °C, and goes to full speed at 90 °C whatever
  the curve says. Here the target is the curve's top point: `ps5-fan target 80` shifts the whole
  curve so full speed comes at 80 °C (42-90). `ps5fan.service` skips itself on 7.3 (the
  `ps5fan.service.d` drop-in), since the controller's servo pattern would fight the kernel.
  With no 7.1 left, it can go: `systemctl disable ps5fan` and delete
  `/etc/systemd/system/ps5fan.service` and its drop-in. `ps5boost.service` stays.
- **Nothing survives a reboot.**

---

## Repository layout

```
bin/
  build-llama.sh                Vulkan build at a pinned commit, patches/ applied in order
  fetch-models.sh               a model from Hugging Face, checksummed (MODEL=qwen4|inkling|inkling-iq3s)
  run-llama.sh                  the llama-server flags: Qwen4-35B-A3B, 262K, text only
  run-llama-inkling.sh          Inkling-2-Mini UD-IQ2_XXS, 262K with vision
  run-llama-inkling-iq3s.sh     Inkling-2-Mini GSQ-RCO IQ3_S, 128K text only (64K with vision)
  llm-mode                      on / off / status
  wait-gpu                      runs before llama-server: waits until llama.cpp sees the GPU
  ps5-fan                       fan target / full speed / back to automatic (kernel 7.1 and 7.3)
  ps5-kernel                    kernel updates from ps5-linux-patches releases
patches/
  01-vulkan-fa-dequant-kv-cap.patch         GGML_VK_FA_DEQUANT_KV_MAX_MB caps the FA K/V scratch
  02-vulkan-prs.patch                       upstream Vulkan PRs not merged yet (Qwen4's MoE speed)
system/                       Part 0: tuning for the console; services and their paths
  ps5-llama.env                 the paths in /etc/default/ps5-llama (what setup-service-user.sh writes)
  setup-service-user.sh         creates the ps5llama user, dirs, env file and sudoers fragment
  migrate-root.sh               moves an old /root install to the new layout, keeps symlinks
  sysctl.d/90-llm-memory.conf   vm.min_free_kbytes
  sysctl.d/91-llm-net.conf      BBR + fq, no slow start after idle
  sysctl.d/92-llm-arp.conf      ARP flux fix (ethernet + Wi-Fi in one subnet)
  modules-load.d/bbr.conf
  udev/90-ps5-gpufreq.rules     GPU governor: performance (top clock)
  zram-generator.conf           compressed swap
  systemd/llama-server.service  the API on :1234
  systemd/oom.conf              drop-in for llama-server: systemd-oomd kills it first
  systemd/ps5-stage-firmware.service.d/ordering.conf   fixes a boot ordering cycle in the image
  systemd/ps5fan.service.d/kernel-7.1-only.conf        ps5_control --fan only on kernel 7.1
dash/                         the web dashboard on :80 and :50080, and its unit
docs/screenshots/             the dashboard images in this README
```

## Credits

- **[ps5-linux](https://github.com/ps5-linux)**: the loader, kernel patches, Ubuntu image and
  `ps5-linux-tools`.
- **[soniciso1/ps5-linux-loader](https://github.com/soniciso1/ps5-linux-loader)**: the 13.60
  loader build that worked on our console.
- **[llama.cpp](https://github.com/ggml-org/llama.cpp)**: the Vulkan backend, pwilkin's
  indexed-bias flash attention (PR #32740) and Ruben Ortlam's Vulkan kernel for it (#32898), which
  make Inkling's long context fit; and the authors of the Vulkan PRs in patch 02 (#33745, #33170,
  #33287, #33286, #33488).
- **[Qwen](https://huggingface.co/Qwen/Qwen4-35B-A3B)** for Qwen4-35B-A3B (Apache-2.0), and
  **[unsloth](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF)** for its GGUF quants.
- **[Thinking Machines](https://huggingface.co/thinkingmachines/Inkling-2-Mini)** for Inkling-2-Mini,
  **[unsloth](https://huggingface.co/unsloth/Inkling-2-Mini-GGUF)** for its GGUF quants, and
  **[ISTA-DASLab](https://huggingface.co/ISTA-DASLab/Inkling-2-Mini-GSQ-RCO-GGUF)** for the GSQ-RCO
  IQ3_S.

## Disclaimer

Sony and PlayStation are registered trademarks of Sony Interactive Entertainment Inc. This project is an independent, fan-made creation and is not affiliated with, endorsed by, sponsored by, or approved by Sony or PlayStation in any way. All trademarks and brand names belong to their respective owners.

## Warranty

None whatsoever. This was a hobby project for me that I decided to upload for whoever could benefit from it. You use it entirely at your own risk & discretion. Pull requests welcome :)

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## Coffee

Did this make you happy? I'd love to do more development like this! Please donate to show your support :)

**PayPal:** [![Donate](https://img.shields.io/badge/Donate-PayPal-green.svg)](https://www.paypal.com/donate/?business=2CGE77L7BZS3S&no_recurring=0)
**BTC:** `1Q4QkBn2Rx4hxFBgHEwRJXYHJjtfusnYfy`
**XMR:** `4AfeGxGR4JqDxwVGWPTZHtX5QnQ3dTzwzMWLBFvysa6FTpTbz8Juqs25XuysVfowQoSYGdMESqnvrEQ969nR9Q7mEgpA5Zm`
