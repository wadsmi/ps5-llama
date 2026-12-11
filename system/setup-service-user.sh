#!/bin/sh
# Create everything the services run under: the ps5llama user, its directories, the paths file
# /etc/default/ps5-llama and the sudoers fragment that lets the dashboard do the few privileged
# things (fan, llama-server on/off, kernel updates). Idempotent: existing files are left alone.
# Run as root, after installing the repo at /opt/ps5-llama and before enabling the services.
set -e
[ "$(id -u)" = 0 ] || { echo "setup-service-user.sh: run as root"; exit 1; }

REPO_DIR=/opt/ps5-llama
USER=ps5llama
GROUP=ps5llama

# the user the services run as; no home, no shell
if ! id "$USER" > /dev/null 2>&1; then
  useradd --system --no-create-home --shell /usr/sbin/nologin \
    --home-dir /var/lib/ps5-llama --comment "ps5-llama services" "$USER"
  usermod -aG render,video "$USER"
  echo "created user $USER"
fi

# data and logs belong to the services; the repo stays root-owned and world-readable
for d in /var/lib/ps5-llama/models /var/lib/ps5-llama/lamacpp /var/lib/ps5-llama/kernel-debs \
         /var/log/ps5-llama; do
  mkdir -p "$d"
  chown "$USER:$GROUP" "$d"
done
mkdir -p "$REPO_DIR"

# the paths, with the FHS layout; edit to move the stack, then re-run this script
if [ ! -f /etc/default/ps5-llama ]; then
  cat > /etc/default/ps5-llama << EOF
# Paths used by ps5-llama's scripts, services and dashboard (see docs/proposal-user-layout.md).
PS5LLAMA_DIR=$REPO_DIR
BIN_DIR=$REPO_DIR/bin
LOG_DIR=/var/log/ps5-llama
MODELS_DIR=/var/lib/ps5-llama/models
LLAMACPP_DIR=/var/lib/ps5-llama/lamacpp
DEBS_DIR=/var/lib/ps5-llama/kernel-debs
EOF
  echo "wrote /etc/default/ps5-llama"
else
  echo "keeping the existing /etc/default/ps5-llama"
fi

# the dashboard's buttons run these as root; nothing else is allowed
if [ ! -f /etc/sudoers.d/ps5llama ]; then
  cat > /etc/sudoers.d/ps5llama << EOF
# ps5llama runs llama-server and the dashboard. These are its only privileged operations.
# The paths must match BIN_DIR in /etc/default/ps5-llama; update both when the layout moves.
$USER ALL=(root) NOPASSWD: $REPO_DIR/bin/ps5-fan, $REPO_DIR/bin/llm-mode, $REPO_DIR/bin/ps5-kernel
EOF
  chmod 440 /etc/sudoers.d/ps5llama
  visudo -cf /etc/sudoers.d/ps5llama > /dev/null || { echo "sudoers fragment invalid"; exit 1; }
  echo "installed /etc/sudoers.d/ps5llama"
fi

# the scripts on PATH for every login, so llm-mode, ps5-fan and ps5-kernel can be typed bare
if [ ! -f /etc/profile.d/ps5-llama.sh ]; then
  echo "export PATH=\$PATH:$REPO_DIR/bin" > /etc/profile.d/ps5-llama.sh
  chmod 644 /etc/profile.d/ps5-llama.sh
  echo "installed /etc/profile.d/ps5-llama.sh"
fi

echo "done. Now: clone the repo to $REPO_DIR, install the units, then"
echo "  systemctl enable --now llama-server llm-dash"