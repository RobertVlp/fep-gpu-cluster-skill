# Hugging Face SFT on the Cluster

## Table of Contents

- Prepare the runtime
- Start from a minimal training script
- Launch a single-node multi-GPU run
- Tune for memory and throughput
- Debug the first failed run

## Prepare the runtime

Install the training stack inside the container:

- `torch`
- `transformers`
- `trl`
- `datasets`
- `accelerate`
- `peft` when using LoRA or QLoRA
- `bitsandbytes` when using 4-bit or 8-bit loading

Pre-stage model checkpoints, tokenizer files, and datasets on the cluster when internet access from compute nodes is uncertain.

Write caches and outputs to the home directory so restarts can reuse them:

```bash
export HF_HOME="$HOME/.cache/huggingface"
export TRANSFORMERS_CACHE="$HF_HOME/transformers"
export WANDB_DIR="$HOME/wandb"
export TOKENIZERS_PARALLELISM=false
```

## Start from a minimal training script

Use a small, argument-driven script first. Scale it only after the one-GPU smoke test succeeds.

```python
import argparse

import torch
from datasets import load_dataset
from transformers import AutoModelForCausalLM, AutoTokenizer
from trl import SFTConfig, SFTTrainer


def parse_args():
    parser = argparse.ArgumentParser()
    parser.add_argument("--model_id", required=True)
    parser.add_argument("--dataset_path", required=True)
    parser.add_argument("--output_dir", required=True)
    parser.add_argument("--max_seq_length", type=int, default=2048)
    parser.add_argument("--per_device_train_batch_size", type=int, default=1)
    parser.add_argument("--gradient_accumulation_steps", type=int, default=16)
    parser.add_argument("--num_train_epochs", type=float, default=1.0)
    return parser.parse_args()


def format_example(example):
    if "text" in example:
        return {"text": example["text"]}
    return {
        "text": "### Prompt\n"
        + example["prompt"].strip()
        + "\n\n### Response\n"
        + example["response"].strip()
    }


def main():
    args = parse_args()
    dataset = load_dataset("json", data_files=args.dataset_path, split="train")
    dataset = dataset.map(format_example, remove_columns=dataset.column_names)

    tokenizer = AutoTokenizer.from_pretrained(args.model_id, use_fast=True)
    if tokenizer.pad_token is None:
        tokenizer.pad_token = tokenizer.eos_token

    bf16 = torch.cuda.is_available() and torch.cuda.is_bf16_supported()
    model = AutoModelForCausalLM.from_pretrained(
        args.model_id,
        torch_dtype=torch.bfloat16 if bf16 else torch.float16,
    )

    config = SFTConfig(
        output_dir=args.output_dir,
        dataset_text_field="text",
        max_seq_length=args.max_seq_length,
        per_device_train_batch_size=args.per_device_train_batch_size,
        gradient_accumulation_steps=args.gradient_accumulation_steps,
        num_train_epochs=args.num_train_epochs,
        learning_rate=2e-5,
        logging_steps=10,
        save_steps=200,
        save_total_limit=2,
        bf16=bf16,
        fp16=not bf16,
        gradient_checkpointing=True,
        report_to="none",
        packing=True,
    )

    trainer = SFTTrainer(
        model=model,
        args=config,
        train_dataset=dataset,
        processing_class=tokenizer,
    )
    trainer.train()
    trainer.save_model(args.output_dir)


if __name__ == "__main__":
    main()
```

Use LoRA or QLoRA when the base model is too large for the available GPU memory. Add `peft_config=...` to `SFTTrainer` only after the base script is already working.

## Launch a single-node multi-GPU run

Use `torchrun` for the common case of one node with several GPUs:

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
cd "$HOME/projects/llm-sft"

export HF_HOME="$HOME/.cache/huggingface"
export TRANSFORMERS_CACHE="$HF_HOME/transformers"
export WANDB_DIR="$HOME/wandb"
export TOKENIZERS_PARALLELISM=false
export OMP_NUM_THREADS="${SLURM_CPUS_PER_TASK:-8}"

srun singularity exec --nv \
  --bind "$HOME:$HOME" \
  "$HOME/images/llm-train.sif" \
  bash -lc '
    torchrun --standalone --nproc_per_node=4 train_sft.py \
      --model_id meta-llama/Llama-3.2-1B-Instruct \
      --dataset_path data/train.jsonl \
      --output_dir outputs/run-01
  '
```

Replace the model, dataset, and output path. Keep the first submission conservative: fewer steps, smaller dataset slice, or a shorter sequence length.

Use a one-GPU smoke test before the real job:

```bash
singularity exec --nv ~/images/llm-train.sif \
  python train_sft.py \
    --model_id meta-llama/Llama-3.2-1B-Instruct \
    --dataset_path data/train.jsonl \
    --output_dir outputs/smoke-test
```

## Tune for memory and throughput

Use these adjustments in order when the job is too large:

- Reduce `per_device_train_batch_size`.
- Increase `gradient_accumulation_steps`.
- Reduce `max_seq_length`.
- Keep `gradient_checkpointing=True`.
- Move to LoRA or QLoRA for larger models.
- Increase GPU count only after the single-GPU and small-data smoke tests are stable.

Use `bf16=True` on A100-class hardware when supported. Fall back to `fp16` otherwise.

## Debug the first failed run

Check these items in order:

1. Confirm the job actually started and is not stuck in the queue:

```bash
squeue -u $USER
scontrol show job <job_id>
```

2. Confirm the container sees the GPUs:

```bash
singularity exec --nv ~/images/llm-train.sif nvidia-smi
singularity exec --nv ~/images/llm-train.sif python -c "import torch; print(torch.cuda.device_count())"
```

3. Confirm the Python stack is installed inside the container:

```bash
singularity exec --nv ~/images/llm-train.sif python -c "import datasets, torch, transformers, trl"
```

4. Confirm the training script can process a few samples on one GPU before scaling to `torchrun`.
