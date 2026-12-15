# RogueBubble

Godot 4.3 project, exported for web and deployed to GitHub Pages by `.github/workflows/deploy.yml`.

## Workflow rules

- **Always commit and push directly to `main`.** Pushing to `main` triggers the build + Pages deploy.
- After every push, start a **background task** that polls the GitHub Actions pipeline for that commit
  until it completes (e.g. `gh api repos/boucherlfg/roguebubble/actions/runs?head_sha=<sha>` every ~20s,
  checking `status`/`conclusion`).
- If the pipeline **fails**, read the failed job logs (`gh api repos/boucherlfg/roguebubble/actions/jobs/<id>/logs`),
  fix the cause, push to `main` again, and poll again. Repeat until it is green.
- Never skip or disable steps to get green.

## Layout

- `project.godot`, `main.tscn`, `main.gd` — base project
- `export_presets.cfg` — "Web" export preset (output `build/web/index.html`)

## Local check before pushing

A green pipeline does not mean the game runs (script errors only show at runtime). Before pushing, run
`godot --headless --import` (Godot 4.3 from github.com/godotengine/godot/releases) and make sure it prints no SCRIPT ERROR.
