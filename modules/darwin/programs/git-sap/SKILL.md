---
name: git-sap
description: Create and manage ordinary linked Git worktrees with git sap, using APFS copy-on-write clones on Apple Silicon Macs. Use instead of git worktree add or git twig for every worktree.
---

# git sap

Always use `git sap` instead of `git worktree add` or `git twig` for every Git worktree on macOS. Each checkout is an ordinary linked Git worktree, so use normal `git` commands inside it.

Sap is early pre-alpha and uses APFS copy-on-write clones (`fclonefileat`) to share disk blocks for unchanged files while keeping edits separate. Unsupported checkouts (sparse checkouts, submodules, custom filters, post-checkout hooks, existing empty destinations, or cross-volume targets) fall back to Git automatically unless `--include` is used.

## Before creating a worktree

1. Follow the repository's `AGENTS.md` and worktree conventions.
2. Inspect existing worktrees with `git sap list --porcelain` (or `-z` for NUL-delimited parsing in scripts).
3. Choose the start point intentionally. The default is `HEAD` (the current checkout's commit, not necessarily `origin/main`).
4. Reuse an existing worktree only after confirming it belongs to your task.

## Commands

```text
git sap new -b <branch> [<path> [<start-point>]] [--include <dir>]...
git sap new [--detach] <path> [<start-point>] [--include <dir>]...
git sap list [--porcelain] [-z]
git sap remove [--force] <path>
git sap warm <branch>
git sap cool
```

- `git sap new -b feature/auth` creates sibling `../<repo>-feature-auth` on a new branch from `HEAD` (slashes become hyphens).
- `git sap new -b fix/ui ../ui origin/main` creates `../ui` on `fix/ui` starting from `origin/main`.
- `git sap new ../login fix/login` reopens an existing branch in a worktree.
- `git sap new --detach ../experiment` creates a detached HEAD worktree.
- `git sap add` is an alias for `git sap new`.
- `--include <dir>` clones an ignored literal directory (relative to repo root) from the current worktree into the new worktree. Repeat the flag for multiple non-overlapping directories. Both worktrees must ignore it, and tracked files inside it stop the checkout. Check for secrets and stale dependencies first.
- `git sap remove <path>` removes a worktree and keeps its branch. Check for uncommitted changes before removing.
- Prewarming is off by default. `git sap warm main` opts in to a local Git hook keeping one spare checkout ready; `git sap cool` removes it.

## Debugging

- `SAP_TRACE=1` shows prewarming, clone counts, or why Sap fell back to Git.
- `SAP_PROFILE=1` prints per-phase timings to stderr.
- `SAP_NO_POOL=1` skips prewarming for one command.
- `SAP_NO_BULK=1` clones files individually.
- `SAP_NO_CLONE=1` delegates the checkout entirely to Git.

Wait for `git sap new` to finish before starting an agent in the new directory. If installation fails after registration, inspect `git worktree list`, the destination, and any printed `sap-stage-*` path before retrying.
