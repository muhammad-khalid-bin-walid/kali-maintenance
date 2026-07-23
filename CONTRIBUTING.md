# Contributing to Kali Maintenance

Thank you for contributing! Here's how to help.

## Getting Started

1. Fork the repository
2. Clone your fork: `git clone https://github.com/YOUR-USERNAME/kali-maintenance.git`
3. Set up pre-commit hooks: `pip install pre-commit && pre-commit install`
4. Create a feature branch: `git checkout -b feature/my-feature`

## Development Workflow

```bash
# Make your changes
vim src/kali-maintenance.sh

# Lint
make lint

# Test
make test

# Build
make build
```

## Coding Standards

- **Shell**: All scripts must pass `shellcheck --severity=style`
- **Indentation**: 4 spaces, no tabs (except Makefile)
- **Line endings**: LF (`\n`)
- **Trailing whitespace**: None
- **Quoting**: Double-quote all variable expansions: `"$var"`
- **Errors**: All code paths must handle errors (`set -euo pipefail`)
- **Functions**: Use `snake_case` prefixed with phase number: `phase_N_name()`
- **Logging**: Use `log`, `logwarn`, `logerr`, `logfatal` — never raw `echo` for diagnostics

## Commit Conventions

```
type(scope): brief description

Body explaining the change (optional).
```

Types: `feat`, `fix`, `docs`, `test`, `refactor`, `style`, `ci`, `chore`
Scope: phase number or component name

Examples:
```
feat(phase-3): add dpkg lock wait with timeout
fix(phase-9): guard _log against empty LOG_FILE
docs(readme): add installation example
test(phase-10): add privilege check test cases
```

## Pull Request Process

1. Update the CHANGELOG.md with your changes
2. Add or update tests in `tests/`
3. Run `make lint && make test && make build` locally
4. Submit PR with a clear title and description
5. Ensure CI passes (lint → test → build)
6. Request review from a maintainer

## Reporting Issues

- **Bug**: Use the bug report template — include `--dry-run` output and `/var/log/kali-maintenance/maintenance.log`
- **Feature**: Use the feature request template — describe use case and expected behaviour

## Code of Conduct

This project follows the [Contributor Covenant](CODE_OF_CONDUCT.md). Be respectful and constructive.
