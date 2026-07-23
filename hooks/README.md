# Pre/Post Maintenance Hooks

Scripts placed in these directories are executed automatically:

- `hooks/pre-maintenance.d/`  — run *before* the maintenance pipeline
- `hooks/post-maintenance.d/` — run *after* the maintenance pipeline

## How it Works

1. All executable files (`*.sh`) in the hook directories are sourced.
2. Hooks run in lexicographic order (e.g., `01-check-disk.sh`, `02-backup-config.sh`).
3. If any pre-hook exits non-zero, the pipeline is aborted.
4. Post-hooks always run (even on pipeline failure).

## Example

```bash
#!/bin/bash
# hooks/pre-maintenance.d/01-check-disk.sh
# Custom pre-check: ensure /home has enough space

required_gb=10
available_gb=$(df --output=avail /home | tail -1)
if (( available_gb < required_gb * 1024 * 1024 )); then
    echo "WARNING: /home has less than ${required_gb} GB free"
    exit 1
fi
```

## Writing Hooks

- Use `#!/bin/bash` shebang.
- Output is captured in the main maintenance log.
- Hook failure is logged but behaviour depends on pre vs post.
- Hooks should be idempotent and fast.
