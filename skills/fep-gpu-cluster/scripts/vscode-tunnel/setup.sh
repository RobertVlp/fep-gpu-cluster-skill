#!/bin/bash
# One-time setup for the VS Code reverse-SSH tunnel to a GPU compute node.
# Safe to re-run: it is idempotent.
set -euo pipefail

BASE="$HOME/.vscode-tunnel"
mkdir -p "$BASE/logs"
chmod 700 "$BASE"

# Port derived from UID so it does not collide with other users on the login node.
PORT=$(( 20000 + ( $(id -u) % 20000 ) ))
echo "$PORT" > "$BASE/port"

# 1. Persistent host key for the user-owned sshd running on the compute node.
#    Persisting it keeps the local known_hosts entry valid across jobs/nodes.
if [ ! -f "$BASE/ssh_host_ed25519_key" ]; then
    ssh-keygen -t ed25519 -N '' -C "vscode-tunnel-hostkey" -f "$BASE/ssh_host_ed25519_key" >/dev/null
    echo "generated sshd host key"
fi
chmod 600 "$BASE/ssh_host_ed25519_key"

# 2. Key used by the compute node to dial back into the login node.
if [ ! -f "$BASE/id_tunnel" ]; then
    ssh-keygen -t ed25519 -N '' -C "vscode-tunnel" -f "$BASE/id_tunnel" >/dev/null
    echo "generated tunnel key"
fi
chmod 600 "$BASE/id_tunnel"

# Authorize it, restricted to port forwarding only (no shell, no pty, no agent).
mkdir -p "$HOME/.ssh"
touch "$HOME/.ssh/authorized_keys"
chmod 700 "$HOME/.ssh"
chmod 600 "$HOME/.ssh/authorized_keys"
if ! grep -qF "$(awk '{print $2}' "$BASE/id_tunnel.pub")" "$HOME/.ssh/authorized_keys"; then
    printf 'restrict,port-forwarding %s\n' "$(cat "$BASE/id_tunnel.pub")" >> "$HOME/.ssh/authorized_keys"
    echo "authorized tunnel key"
fi

# 3. sshd config for the unprivileged sshd on the compute node.
SFTP_SERVER=""
for cand in /usr/libexec/openssh/sftp-server /usr/lib/openssh/sftp-server /usr/lib/ssh/sftp-server; do
    if [ -x "$cand" ]; then SFTP_SERVER="$cand"; break; fi
done
[ -n "$SFTP_SERVER" ] || SFTP_SERVER="/usr/libexec/openssh/sftp-server"
cat > "$BASE/sshd_config" <<EOF
# Unprivileged sshd, runs as $USER inside the SLURM job on the compute node.
ListenAddress 127.0.0.1
HostKey $BASE/ssh_host_ed25519_key
AuthorizedKeysFile $HOME/.ssh/authorized_keys
PidFile $BASE/logs/sshd.pid
UsePAM no
PasswordAuthentication no
KbdInteractiveAuthentication no
ChallengeResponseAuthentication no
PubkeyAuthentication yes
AllowTcpForwarding yes
PermitTunnel no
X11Forwarding no
PrintMotd no
StrictModes yes
LogLevel VERBOSE
Subsystem sftp $SFTP_SERVER
EOF
chmod 600 "$BASE/sshd_config"

echo "setup complete: BASE=$BASE PORT=$PORT sftp=$SFTP_SERVER"
