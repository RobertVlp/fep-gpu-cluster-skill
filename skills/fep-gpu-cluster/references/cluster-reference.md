# Cluster Reference

## Table of Contents

- Access the cluster
- Configure SSH and SSHFS
- Stage files and choose storage
- Discover resources and inspect jobs
- Triage common failures

## Access the cluster

Use the FEP gateway as the entry point:

```bash
ssh <username>@fep.grid.pub.ro
```

Use the user's Moodle credentials unless they already have SSH keys configured.

Install a public key on the gateway to reduce repeated interactive authentication:

```bash
mkdir -p ~/.ssh
cat ~/.ssh/id_rsa.pub >> ~/.ssh/authorized_keys
chmod 700 ~/.ssh
chmod 600 ~/.ssh/authorized_keys
```

Prefer copying an existing public key into `authorized_keys`. Do not move private keys onto the cluster.

## Configure SSH and SSHFS

Create an SSH alias when the task involves repeated logins, `rsync`, or SSHFS:

```sshconfig
Host fep
    HostName fep.grid.pub.ro
    User <username>
    IdentityFile /absolute/path/to/id_rsa
```

Use an absolute path in `IdentityFile`. The cluster guide calls out SSHFS failures when the SSH config uses a relative path.

Use SSHFS instead of VS Code Remote when the user wants local editing against cluster files:

```bash
mkdir -p ~/mnt/fep
sshfs fep:/home/<username> ~/mnt/fep
fusermount -u ~/mnt/fep
```

Mount only the project or home directory that the task actually needs.

Note that compute nodes do not accept inbound SSH, so `ProxyJump` to a node such as `dgxh100-precis-wn01` times out. To run an IDE on the node itself, read `vscode-remote.md` and use the reverse tunnel workflow.

## Stage files and choose storage

Store code, datasets, checkpoints, logs, and generated artifacts under the cluster home directory by default. The source guide explicitly recommends using the home directory on FEP.

Use `rsync` for repeatable project syncs:

```bash
rsync -avzh --info=progress2 ./project/ fep:~/project/
rsync -avzh --info=progress2 fep:~/project/outputs/ ./outputs/
```

Use `scp` only for small one-off transfers:

```bash
scp llm-train.sif fep:~/images/
```

Keep source code and large checkpoints separate so repeated uploads do not resend multi-gigabyte artifacts.

## Discover resources and inspect jobs

Treat the values below as examples from the guide, not guaranteed truth. The guide uses partition `dgxa100` and account `student`; verify both live before hard-coding them.

Use these commands to discover the current scheduler state:

```bash
sinfo
scontrol show partition dgxa100
sacctmgr show assoc user=$USER
squeue -u $USER
scontrol show job <job_id>
```

Use an interactive shell for debugging, environment checks, or on-cluster builds:

```bash
srun -p dgxa100 -A student --pty /bin/bash
```

Add resource flags when the task needs them, for example:

```bash
srun -p dgxa100 -A student --gres=gpu:1 --cpus-per-task=8 --mem=32G --time=01:00:00 --pty /bin/bash
```

Use these commands during and after submission:

```bash
sbatch run_job.slurm
squeue -u $USER
tail -f slurm-<job_id>.out
scancel <job_id>
```

## Triage common failures

### Invalid account or partition

Symptom:

```text
sbatch: error: Batch job submission failed: Invalid account or account/partition combination
```

Action:

- Add the correct `-A <account>` flag or `#SBATCH -A <account>` line.
- Re-check the partition with `sinfo` and `sacctmgr show assoc user=$USER`.

### SSHFS login works but mount fails

Symptom:

- `ssh` succeeds, but `sshfs` reports a connection or authentication error.

Action:

- Ensure the host alias in `~/.ssh/config` has the correct `User`.
- Use an absolute `IdentityFile` path.
- Re-run the mount through the alias instead of typing the raw hostname each time.

### Fakeroot build is denied on the cluster

Symptom:

- `singularity build --fakeroot ...` fails on the cluster.

Action:

- Build the image locally instead.
- Transfer the finished `.sif` to the cluster with `rsync` or `scp`.

### GPU is not visible inside the container

Symptom:

- `torch.cuda.is_available()` is false or `nvidia-smi` fails inside the container.

Action:

- Confirm the job actually requested GPUs.
- Run the container with `singularity exec --nv` or `apptainer exec --nv`.
- Test with:

```bash
singularity exec --nv image.sif python -c "import torch; print(torch.cuda.device_count())"
```

### Training runs out of memory

Action:

- Request more memory or more GPUs if the workload justifies it.
- Reduce `per_device_train_batch_size`.
- Increase `gradient_accumulation_steps`.
- Reduce `max_seq_length`.
- Enable gradient checkpointing or use LoRA or QLoRA if the model is large.
