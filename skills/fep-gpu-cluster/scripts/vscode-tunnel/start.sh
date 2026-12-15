#!/bin/bash
# Start (or show) the VS Code tunnel job on a GPU node.
#   ./start.sh [gpus] [time] [partition]
# e.g. ./start.sh 2 08:00:00 dgxh100
# Override the SLURM account with ACCOUNT=<name> if it is not "student".
set -euo pipefail

BASE="$HOME/.vscode-tunnel"
GPUS="${1:-1}"
WALLTIME="${2:-04:00:00}"
PARTITION="${3:-dgxh100}"
ACCOUNT="${ACCOUNT:-student}"

RUNNING=$(squeue -u "$USER" -n vscode-tunnel -h -o "%i %T" | awk '$2=="RUNNING"{print $1}' | head -1)
if [ -n "$RUNNING" ]; then
    echo "tunnel job $RUNNING is already running:"
    cat "$BASE/state" 2>/dev/null
    exit 0
fi

mkdir -p "$BASE/logs"
JOB=$(sbatch --parsable \
        --chdir="$BASE/logs" \
        --partition="$PARTITION" \
        --account="$ACCOUNT" \
        --gres=gpu:"$GPUS" \
        --time="$WALLTIME" \
        "$BASE/tunnel.slurm")
echo "submitted job $JOB (partition=$PARTITION account=$ACCOUNT gpus=$GPUS time=$WALLTIME)"

echo -n "waiting for the tunnel"
for _ in $(seq 1 120); do
    if [ -f "$BASE/state" ] && grep -q "JOB_ID=$JOB" "$BASE/state" 2>/dev/null; then
        echo " ready"
        cat "$BASE/state"
        exit 0
    fi
    sleep 2
    echo -n "."
done

echo " timed out"
echo "--- squeue ---"; squeue -j "$JOB" -o "%i %T %R"
echo "--- log ---";    tail -30 "$BASE/logs/job-$JOB.out" 2>/dev/null
exit 1
