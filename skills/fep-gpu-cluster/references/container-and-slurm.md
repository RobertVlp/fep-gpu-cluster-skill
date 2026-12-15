# Container and SLURM Recipes

## Table of Contents

- Choose the image strategy
- Build a `.sif` from a definition file
- Build a `.sif` from Docker
- Use interactive sessions
- Submit single-GPU and multi-GPU jobs
- Monitor and debug the run

## Choose the image strategy

Prefer the simplest path that keeps the runtime reproducible:

- Reuse an existing `.sif` when the required stack is already available.
- Build locally and transfer the `.sif` when the image is custom and `--fakeroot` on the cluster is unreliable.
- Build from an interactive compute allocation only when the user explicitly wants an on-cluster build and the cluster permits it.

Treat `apptainer` and `singularity` as equivalent command families. The guide uses `singularity`, but the project may expose `apptainer` instead.

## Build a `.sif` from a definition file

Use a definition file when only a few Python packages need to be layered on top of an existing CUDA or PyTorch base image.

Example definition file:

```text
Bootstrap: docker
From: pytorch/pytorch:2.5.1-cuda12.1-cudnn9-runtime

%post
    python -m pip install --no-cache-dir \
        accelerate \
        datasets \
        peft \
        trl \
        transformers

%environment
    export HF_HOME=/root/.cache/huggingface
    export TOKENIZERS_PARALLELISM=false
```

Build locally when possible:

```bash
apptainer build --fakeroot llm-train.sif llm-train.def
rsync -avzh --info=progress2 llm-train.sif fep:~/images/
```

Build from the cluster only from an interactive allocation:

```bash
srun -p dgxa100 -A student --gres=gpu:1 --pty /bin/bash
singularity build --fakeroot llm-train.sif llm-train.def
exit
```

If `--fakeroot` fails, stop using the cluster as the build host and move the build to the local machine.

## Build a `.sif` from Docker

Use Docker first when the environment needs finer control over CUDA packages, system libraries, or build steps.

Minimal Dockerfile pattern:

```dockerfile
FROM nvidia/cuda:12.5.1-cudnn-devel-ubuntu22.04

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y \
    build-essential \
    curl \
    git \
    python3 \
    python3-pip && \
    rm -rf /var/lib/apt/lists/*

RUN python3 -m pip install --no-cache-dir \
    accelerate \
    datasets \
    peft \
    trl \
    transformers
```

Convert the Docker image into a `.sif`:

```bash
docker build -t llm-train:latest .
docker save -o llm-train.tar llm-train:latest
apptainer build llm-train.sif docker-archive://llm-train.tar
rsync -avzh --info=progress2 llm-train.sif fep:~/images/
```

## Use interactive sessions

Use an interactive session to inspect the node, test imports, verify GPU visibility, or debug a training script before a real batch run:

```bash
srun -p dgxa100 -A student --gres=gpu:1 --cpus-per-task=8 --mem=32G --time=01:00:00 --pty /bin/bash
```

After the allocation starts, test the container:

```bash
singularity exec --nv ~/images/llm-train.sif nvidia-smi
singularity exec --nv ~/images/llm-train.sif python -c "import torch; print(torch.cuda.device_count())"
```

Prefer finding container and dependency problems here instead of after a long `sbatch` wait.

## Submit single-GPU and multi-GPU jobs

Use direct `sbatch` arguments only for very small runs:

```bash
sbatch -p dgxa100 -A student --gres=gpu:1 --time=720 run_job.slurm
```

Prefer a script once the job needs multiple scheduler options or environment variables.

Single-GPU template:

```bash
#!/bin/bash
#SBATCH --job-name=debug-train
#SBATCH -A student
#SBATCH --partition=dgxa100
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --gres=gpu:1
#SBATCH --cpus-per-task=8
#SBATCH --mem=32G
#SBATCH --time=02:00:00
#SBATCH --output=slurm-%x-%j.out
#SBATCH --error=slurm-%x-%j.err

set -euo pipefail
cd "$HOME/project"

export HF_HOME="$HOME/.cache/huggingface"
export TOKENIZERS_PARALLELISM=false

srun singularity exec --nv \
  --bind "$HOME:$HOME" \
  "$HOME/images/llm-train.sif" \
  bash -lc 'python train.py --config configs/debug.yaml'
```

Single-node multi-GPU template:

```bash
#!/bin/bash
#SBATCH --job-name=sft-4gpu
#SBATCH -A student
#SBATCH --partition=dgxa100
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --gres=gpu:4
#SBATCH --cpus-per-task=16
#SBATCH --mem=128G
#SBATCH --time=08:00:00
#SBATCH --output=slurm-%x-%j.out
#SBATCH --error=slurm-%x-%j.err

set -euo pipefail
cd "$HOME/project"

export HF_HOME="$HOME/.cache/huggingface"
export TOKENIZERS_PARALLELISM=false
export OMP_NUM_THREADS="${SLURM_CPUS_PER_TASK:-8}"

srun singularity exec --nv \
  --bind "$HOME:$HOME" \
  "$HOME/images/llm-train.sif" \
  bash -lc 'torchrun --standalone --nproc_per_node=4 train_sft.py --config configs/sft.yaml'
```

Use `--gres=gpu:<type>:<count>` only when the cluster policy or partition requires an explicit GPU type, for example `--gres=gpu:tesla_a100:1`.

Generate this script instead of hand-writing it when the task is repetitive:

```bash
python3 scripts/render_slurm_job.py \
  --job-name sft-4gpu \
  --account student \
  --partition dgxa100 \
  --gpus 4 \
  --cpus-per-task 16 \
  --mem 128G \
  --time 08:00:00 \
  --image "$HOME/images/llm-train.sif" \
  --workdir "$HOME/project" \
  --env HF_HOME="$HOME/.cache/huggingface" \
  --env TOKENIZERS_PARALLELISM=false \
  --env OMP_NUM_THREADS=16 \
  --bind "$HOME:$HOME" \
  --command "torchrun --standalone --nproc_per_node=4 train_sft.py --config configs/sft.yaml" \
  --output-file run_sft.slurm
```

## Monitor and debug the run

Use these commands after submission:

```bash
sbatch run_sft.slurm
squeue -u $USER
scontrol show job <job_id>
tail -f slurm-<job_id>.out
```

Inspect the container command first when the job starts but exits immediately. Inspect account, partition, time, and memory settings first when the job never starts.
