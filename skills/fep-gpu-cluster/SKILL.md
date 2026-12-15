---
name: fep-gpu-cluster
description: Prepare, submit, monitor, and troubleshoot jobs on the FEP GPU cluster reached through SSH at `fep.grid.pub.ro`, especially when work must run inside Apptainer/Singularity containers under SLURM with one or more GPUs. Use when Codex needs to configure SSH or SSHFS access, attach VS Code Remote-SSH to a GPU compute node through a reverse SSH tunnel, sync code or data, build or transfer `.sif` images, request interactive GPU shells with `srun`, submit `sbatch` jobs, or run multi-GPU training such as Hugging Face TRL `SFTTrainer`, `torchrun`, `accelerate`, or other PyTorch workloads on this cluster.
---

# FEP GPU Cluster

## Overview

Use this skill to convert a local ML project into a runnable cluster workload. Keep `SKILL.md` focused on the execution path and load the reference files only when the task needs connection details, SLURM or container recipes, or Hugging Face SFT patterns.

## Workflow

1. Confirm access and storage.
- Verify SSH access to `fep.grid.pub.ro`.
- Keep code, data, checkpoints, and logs under the cluster home directory unless the user says otherwise.
- If the user wants an IDE running on the GPU node itself, read `references/vscode-remote.md` and set up the VS Code reverse tunnel.
- If the user only wants local editing against cluster files, read `references/cluster-reference.md` and use SSHFS.

2. Identify the execution shape.
- Use an interactive allocation when the user is debugging the environment, inspecting GPUs, or building and testing a container.
- Use `sbatch` for training, evaluation, or any long-running job.
- Decide whether the job is CPU-only, single-GPU, or single-node multi-GPU before writing the launch command.

3. Settle the container plan.
- Prefer an existing `.sif` image when available.
- Otherwise build locally and transfer it, or build from an interactive compute node if the cluster permits `--fakeroot`.
- Read `references/container-and-slurm.md` when you need definition files, Docker-to-SIF conversion, or starter SLURM scripts.
- Never omit `--nv` for GPU jobs.

4. Build the launch command.
- Use `python ...` for plain single-process jobs.
- Use `torchrun --standalone --nproc_per_node=<gpu_count> ...` for single-node multi-GPU PyTorch jobs.
- Read `references/hf-sft.md` for TRL or Hugging Face SFT work and align the training script, caches, and output directories with that guide.
- Generate a starter batch script with `scripts/render_slurm_job.py` when the job would otherwise be mostly boilerplate.

5. Submit, monitor, and iterate.
- Submit with `sbatch`.
- Monitor with `squeue -u $USER`, `scontrol show job <job_id>`, and log tails.
- Cancel with `scancel <job_id>`.
- If a run fails, check scheduler or account issues first, then container or GPU visibility, then training-code errors.

## Decision Rules

- Confirm account and partition with `sacctmgr show assoc user=$USER` and `sinfo` instead of guessing.
- Prefer explicit `#SBATCH` directives over dense one-line `sbatch` invocations once the job needs multiple resources or environment variables.
- Write deterministic job artifacts: explicit log paths, working directory, image path, and launch command.
- Assume the common case is one node with multiple GPUs unless the user explicitly asks for multinode training. If the task is truly multinode, adapt the generated script manually.
- Stage datasets and model artifacts on the cluster ahead of time when network access is uncertain. Do not assume internet access from compute nodes.
- Treat an interactive IDE session as an allocation, not a login. Request the smallest useful GPU count and walltime, and keep long training runs in separate `sbatch` jobs.
- Dry-run new training code on one GPU and a small sample before scaling to the full allocation.

## Resources

- `references/cluster-reference.md`: Read for SSH login, SSH config, SSHFS, storage expectations, cluster discovery, and troubleshooting.
- `references/vscode-remote.md`: Read to attach VS Code Remote-SSH to a GPU compute node through a reverse SSH tunnel published on the login node.
- `references/container-and-slurm.md`: Read for Apptainer or Singularity image strategy, interactive builds, SLURM submission patterns, and batch templates.
- `references/hf-sft.md`: Read for a single-node multi-GPU Hugging Face or TRL SFT workflow, a starter training script, and runtime tuning advice.
- `scripts/render_slurm_job.py`: Use to generate a starter batch script for containerized GPU jobs.
- `scripts/vscode-tunnel/`: Copy to `~/.vscode-tunnel` on the cluster to install the VS Code tunnel; `setup.sh` once, then `start.sh` and `status.sh`.

## Output Checklist

When using this skill for a real request, produce:
- the exact sync, build, and submit commands
- the final `.slurm` script or generated command file
- the monitoring commands
- the first debugging checks if the submission or job fails
