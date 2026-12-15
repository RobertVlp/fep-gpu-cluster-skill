# VS Code on a GPU Compute Node

## Table of Contents

- When to use this
- How the connection works
- Install the tunnel on the cluster
- Configure the local SSH client
- Start the tunnel and connect
- Daily use
- Triage common failures

## When to use this

Use this workflow when the user wants an IDE attached to the GPU node itself: browsing and editing files, running notebooks or training scripts in an integrated terminal, and using extensions that must execute where the GPUs are.

Compute nodes on this cluster are not directly reachable. Inbound SSH to a node such as `dgxh100-precis-wn01` times out even from the login node, so `ProxyJump fep` alone is not enough. The node must dial back out to the login node.

Prefer this workflow over SSHFS when the user wants terminals, debugging, and extensions on the node. Prefer SSHFS (see `cluster-reference.md`) when the user only wants to edit files locally and submit batch jobs.

Do not use this to hold GPUs idle. The allocation is a normal SLURM job that consumes the user's fair share for its whole walltime, so request the smallest useful GPU count and walltime.

## How the connection works

```
VS Code (local) --ProxyJump--> fep login node --reverse tunnel--> sshd inside the SLURM job on the GPU node
```

1. A SLURM job on the GPU node starts an unprivileged `sshd` owned by the user, bound to that node's loopback on a UID-derived port.
2. The same job opens `ssh -R <port>:127.0.0.1:<port>` back to the login node, publishing that `sshd` on the login node's loopback.
3. VS Code Remote-SSH connects to `127.0.0.1:<port>` *as seen from the login node*, using `ProxyJump fep`.

Key properties to rely on:

- The home directory is shared (NFS) across the login node and the compute nodes, so one `~/.ssh/authorized_keys` and one persistent host key serve every node.
- The persistent host key means the local `known_hosts` entry stays valid even though the job lands on a different node each time. Pin it with `HostKeyAlias`.
- Everything runs inside the job's cgroup, so a terminal opened in VS Code sees exactly the allocated GPUs, CPUs, and memory. Nothing survives the job.
- The port is derived from the UID (`20000 + UID % 20000`) so it does not collide with other users on the shared login node.

Verify the login node is a single host before relying on the tunnel. If `fep.grid.pub.ro` round-robins across several frontends, the reverse tunnel and the VS Code jump can land on different machines; pin an explicit frontend hostname in both places if so.

## Install the tunnel on the cluster

Copy the helper scripts to the cluster home directory and run the one-time setup:

```bash
rsync -az scripts/vscode-tunnel/ fep:~/.vscode-tunnel/
ssh fep 'bash ~/.vscode-tunnel/setup.sh'
```

`setup.sh` is idempotent. It generates a persistent `sshd` host key, generates a dedicated tunnel key and authorizes it with `restrict,port-forwarding`, writes an unprivileged `sshd_config` with absolute paths, and records the chosen port in `~/.vscode-tunnel/port`.

The unprivileged `sshd` needs `UsePAM no`, a user-owned `HostKey`, a writable `PidFile`, and a port above 1024. It authenticates against the normal `~/.ssh/authorized_keys`, so any key that already logs into the login node also reaches the compute node.

## Configure the local SSH client

Add a host entry pointing at the forwarded port, jumping through the login node:

```sshconfig
Host dgxh100
    HostName 127.0.0.1
    Port 34321
    User <username>
    ProxyJump fep
    IdentityFile /absolute/path/to/key
    IdentitiesOnly yes
    HostKeyAlias dgxh100-tunnel
    StrictHostKeyChecking accept-new
    ServerAliveInterval 30
    ServerAliveCountMax 3
```

Replace the port with the value in `~/.vscode-tunnel/port`. `HostKeyAlias` keeps the entry stable and stops it from colliding with other `127.0.0.1` tunnels in `known_hosts`.

If the user runs WSL with VS Code installed on Windows, the Remote-SSH extension uses the **Windows** OpenSSH client and `C:\Users\<user>\.ssh\config`, not the WSL config. Edit the Windows config and reference a Windows key path. Editing only the WSL config has no effect on VS Code.

Set the remote platform in VS Code `settings.json` so Remote-SSH does not block on a platform prompt:

```json
"remote.SSH.remotePlatform": { "dgxh100": "linux", "fep": "linux" }
```

Ensure the `ms-vscode-remote.remote-ssh` extension is installed. After installing it, launch a **new** VS Code window; a window that was already open will not have the SSH resolver registered.

## Start the tunnel and connect

```bash
ssh fep '~/.vscode-tunnel/start.sh'              # 1 GPU, 4h, dgxh100
ssh fep '~/.vscode-tunnel/start.sh 4 08:00:00'   # 4 GPUs, 8h
```

`start.sh` refuses to submit a second job if one is already running, submits the allocation, then waits until the tunnel reports ready and prints the job id, node, and port.

Verify the path end to end before handing over to VS Code:

```bash
ssh dgxh100 'hostname -f; nvidia-smi --query-gpu=name --format=csv,noheader; nproc'
```

Then open VS Code on the remote folder:

```bash
code --folder-uri "vscode-remote://ssh-remote+dgxh100/export/home/<path>/<to>/<home>"
```

Confirm the server actually came up on the node rather than trusting the window:

```bash
ssh dgxh100 'pgrep -af "\.vscode-server" | head'
```

## Daily use

```bash
ssh fep '~/.vscode-tunnel/status.sh'         # job state, node, port, remaining time
ssh fep '~/.vscode-tunnel/status.sh stop'    # scancel the tunnel job
```

The job ends at its walltime and takes the `sshd`, the tunnel, and every VS Code server process with it. Start a new one and reconnect; the host key is persistent, so no `known_hosts` churn.

Files live on shared storage, so work is never lost when the job ends. Treat the node as disposable and keep long training runs in separate `sbatch` jobs rather than inside the IDE session.

## Triage common failures

### `start.sh` times out waiting for the tunnel

Action:

- Check whether the job is still pending: `squeue -j <job_id> -o "%i %T %R"`.
- Read the job log at `~/.vscode-tunnel/logs/job-<job_id>.out`.
- Read the sshd log at `~/.vscode-tunnel/logs/sshd-<job_id>.log`.

### Remote port forwarding failed

Symptom:

```text
Warning: remote port forwarding failed for listen port 34321
```

Action:

- A previous tunnel is still holding the port. Cancel stale jobs with `~/.vscode-tunnel/status.sh stop`.
- Check for leftover listeners on the login node with `ss -ltnp | grep <port>`.
- The job retries every 5 seconds, so it recovers once the port frees up.

### Host key verification failed on the jump host

Symptom:

- The connection dies at the login node with a changed-host-key warning, often only on one of the two SSH clients.

Action:

- Compare the offered key against a client that still works, or against `ssh-keyscan <login-host>`.
- Only after the fingerprints match a trusted source, remove the stale entry and re-add the current keys.
- On WSL plus Windows setups, remember the two clients keep separate `known_hosts` files.

### VS Code opens a local window instead of a remote one

Action:

- Confirm `ms-vscode-remote.remote-ssh` is installed, then open a new window.
- Check the extension host log for the window under `%APPDATA%\Code\logs\<timestamp>\window*\exthost\`; the SSH resolver must activate.
- Launch the editor detached from the shell. If the launching process is killed, it takes the editor with it.

### GPUs are not visible in the VS Code terminal

Action:

- Confirm the tunnel job actually requested GPUs: `~/.vscode-tunnel/status.sh`.
- Restart the tunnel with an explicit count, for example `start.sh 2 08:00:00`.
- `CUDA_VISIBLE_DEVICES` is not exported into the SSH session; rely on the cgroup, which already limits `nvidia-smi` to the allocation.
