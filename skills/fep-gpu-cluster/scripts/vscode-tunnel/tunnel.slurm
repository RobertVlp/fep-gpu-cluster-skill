#!/bin/bash
#SBATCH --job-name=vscode-tunnel
#SBATCH --partition=dgxh100
#SBATCH --account=student
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --gres=gpu:1
#SBATCH --time=04:00:00
#SBATCH --output=job-%j.out
#SBATCH --error=job-%j.out

# Publishes an unprivileged sshd running on this compute node back to the
# login node through a reverse SSH tunnel, so VS Code Remote-SSH can reach it
# via ProxyJump. Everything dies with the job.

set -uo pipefail

BASE="$HOME/.vscode-tunnel"
PORT=$(cat "$BASE/port")
LOGIN_HOST="${LOGIN_HOST:-fep.grid.pub.ro}"
SSHD_LOG="$BASE/logs/sshd-$SLURM_JOB_ID.log"

echo "[$(date +%T)] job $SLURM_JOB_ID on $(hostname -s), port $PORT"
nvidia-smi --query-gpu=index,name --format=csv,noheader 2>/dev/null || echo "no GPUs allocated"

cleanup() {
    echo "[$(date +%T)] shutting down"
    [ -n "${SSHD_PID:-}" ] && kill "$SSHD_PID" 2>/dev/null
    [ -n "${TUNNEL_PID:-}" ] && kill "$TUNNEL_PID" 2>/dev/null
    rm -f "$BASE/state"
}
trap cleanup EXIT TERM INT

# 1. Unprivileged sshd bound to this node's loopback only.
/usr/sbin/sshd -D -f "$BASE/sshd_config" -p "$PORT" -E "$SSHD_LOG" &
SSHD_PID=$!
sleep 2
if ! kill -0 "$SSHD_PID" 2>/dev/null; then
    echo "ERROR: sshd failed to start"; sed -n '1,40p' "$SSHD_LOG"; exit 1
fi
echo "[$(date +%T)] sshd up (pid $SSHD_PID) on 127.0.0.1:$PORT"

# 2. Reverse tunnel back to the login node, with auto-reconnect.
(
    while true; do
        ssh -N -T \
            -i "$BASE/id_tunnel" \
            -o IdentitiesOnly=yes \
            -o ExitOnForwardFailure=yes \
            -o StrictHostKeyChecking=accept-new \
            -o ServerAliveInterval=30 \
            -o ServerAliveCountMax=3 \
            -R "127.0.0.1:$PORT:127.0.0.1:$PORT" \
            "$USER@$LOGIN_HOST"
        echo "[$(date +%T)] tunnel dropped (rc=$?), retrying in 5s"
        sleep 5
    done
) &
TUNNEL_PID=$!

sleep 3
cat > "$BASE/state" <<EOF
JOB_ID=$SLURM_JOB_ID
NODE=$(hostname -s)
PORT=$PORT
LOGIN_HOST=$LOGIN_HOST
GPUS=${SLURM_GPUS_ON_NODE:-0}
STARTED=$(date -Is)
EOF

echo "[$(date +%T)] tunnel established -> $LOGIN_HOST:$PORT"
echo "connect with: ssh dgxh100"

# 3. Hold the allocation for the requested walltime.
while kill -0 "$SSHD_PID" 2>/dev/null; do
    sleep 30
done
echo "[$(date +%T)] sshd exited"
