# fep-gpu-cluster skill

An agent skill for the FEP GPU cluster at `fep.grid.pub.ro` (UPB). Your coding agent uses it to run workloads on the cluster's GPUs through SLURM and Apptainer/Singularity containers.

## Use cases

- Attach VS Code Remote-SSH to a GPU compute node through a reverse SSH tunnel, with terminals and extensions on the node.
- Mount your cluster home over SSHFS and edit files locally.
- Sync code, datasets, and checkpoints with `rsync`.
- Build `.sif` images locally or on a compute node, or convert Docker images.
- Open interactive GPU shells with `srun` for debugging.
- Generate and submit `sbatch` jobs, then monitor, tail logs, and cancel them.
- Fine-tune LLMs with Hugging Face TRL `SFTTrainer` on one node with several GPUs (`torchrun`, `accelerate`).
- Triage failures: wrong account or partition, GPUs missing inside the container, OOM, tunnel errors.

The skill holds the commands and templates. This README covers what you need before your agent can use it.

## Layout

```
skills/fep-gpu-cluster/
├── SKILL.md                 # entry point the agent loads
├── references/              # SSH/SSHFS, VS Code tunnel, containers + SLURM, HF SFT
└── scripts/                 # SLURM job renderer, VS Code tunnel helpers
```

## Prerequisites

- An FEP account. You log in with your Moodle credentials.
- An OpenSSH client and `rsync` on your machine.
- Optional: VS Code with the `ms-vscode-remote.remote-ssh` extension, `sshfs`, and Apptainer if you build images locally.

## Passwordless SSH setup

The skill expects an SSH alias named `fep` that logs in without a password prompt.

1. Generate a key if you don't have one:

   ```bash
   ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519_fep
   ```

2. Copy the public key to the cluster. You type your Moodle password one last time.

   Linux/macOS:

   ```bash
   ssh-copy-id -i ~/.ssh/id_ed25519_fep.pub <username>@fep.grid.pub.ro
   ```

   Windows PowerShell:

   ```powershell
   Get-Content $HOME\.ssh\id_ed25519_fep.pub | ssh <username>@fep.grid.pub.ro "mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys"
   ```

3. Add the alias to `~/.ssh/config` (`C:\Users\<you>\.ssh\config` on Windows). Use an absolute key path.

   ```sshconfig
   Host fep
       HostName fep.grid.pub.ro
       User <username>
       IdentityFile /absolute/path/to/.ssh/id_ed25519_fep
       IdentitiesOnly yes
   ```

4. Test it. You should land on the login node with no prompt.

   ```bash
   ssh fep hostname
   ```

The VS Code tunnel needs a second host entry. Your agent adds it during setup, following `references/vscode-remote.md`.

## Install

Paste this into your coding agent (Copilot, Claude Code, Codex, Cursor):

```text
Help me install the agent skill from https://github.com/RobertVlp/fep-gpu-cluster-skill.
Copy skills/fep-gpu-cluster into my agent's skills directory (for example ~/.agents/skills,
~/.claude/skills, or ~/.copilot/skills, depending on which agent I use).
Then check that `ssh fep hostname` works without a password. If it fails, walk me through
the "Passwordless SSH setup" section of the repository README.
```

Or install it with the skills CLI:

```bash
npx skills add RobertVlp/fep-gpu-cluster-skill
```

Then ask your agent things like "open VS Code on an H100 node for 4 hours" or "fine-tune Qwen on my dataset with SFT on 4 GPUs".

## Contributing

Contributions are open. Send a pull request if you find wrong partition names, a better container recipe, or a new workflow.
