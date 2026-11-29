# Sightline Threat Meters

A threat meter for healers. Two windows follow your focus and your target:
a hostile unit shows threat on that mob, and a friendly unit shows threat on
whatever that player is fighting.

- CurseForge: https://www.curseforge.com/wow/addons/sightline-threat-meters
- In game: `/stm` (options), `/stm test`, `/stm lock`, `/stm unlock`, `/stm reset`, `/stm probe`

## Project layout

| Path | What it is |
|---|---|
| `Sightline.toc` | Addon metadata, supported game versions, file load order |
| `Sightline.lua` | All addon code |
| `Libs/` | Bundled libraries for the minimap button (LibStub, CallbackHandler, LibDataBroker, LibDBIcon) |
| `Media/` | In-game icons (TGA) |
| `CHANGELOG.md` | Release notes, uploaded with each release |
| `tests/` | Mocked tests (Python + Lua) |
| `curseforge/` | Project page text and logo source files |
| `CLAUDE.md` | Context for Claude Code sessions in this folder |

## Setup

### 1. VS Code extensions

Open this folder in VS Code and accept the recommended extensions, or install them by hand:

- **Lua** (sumneko.lua): highlighting, error checking and autocomplete
- **WoW API** (ketho.wow-api): WoW function docs and autocomplete, plus `.toc` highlighting

### 2. Link the folder into WoW

Delete any existing `Sightline` folder in your AddOns folder, then run this in
a Command Prompt (junctions don't need administrator rights):

```
mklink /J "D:\World of Warcraft\_forever_\Interface\AddOns\Sightline" "C:\Users\CronikCRS\Documents\Projects\Sightline"
```

WoW now loads the addon straight from this folder. Save in VS Code, then
`/reload` in game. Repeat with `_retail_`, `_classic_` and so on to test other
game versions from the same files.

Changes to `Sightline.toc`, or adding or renaming files, need a full game
restart. `/reload` isn't enough.

The game also loads `tests/`, `curseforge/` and these docs through the link,
but it only runs files listed in the `.toc`, so they're ignored.

### 3. Git and GitHub

In VS Code: **Source Control > Initialize Repository**, commit, then
**Publish to GitHub**.

## Running the tests

Install Python, then once:

```
pip install lupa
```

Run before every release (from the project folder):

```
python tests/run_tests.py
```

Add `-v` to see each test's full output. The tests load the addon into Lua
with a mock of the WoW API, so they catch crashes and logic bugs, including
Forever's hidden ("secret") values. They can't prove how the real game
behaves, so still test in game.

## Releasing a new version

1. Update `## Version:` in `Sightline.toc`.
2. Add the version's notes at the top of `CHANGELOG.md`.
3. Run the tests.
4. Commit, then tag and push:
   ```
   git tag v1.0.2
   git push origin v1.0.2
   ```

### Automatic CurseForge releases (one-time setup)

Pushing a tag starts the GitHub Action in `.github/workflows/release.yml`,
which uses BigWigs Packager to build the zip (leaving out everything listed
in `.pkgmeta`) and upload it to CurseForge with `CHANGELOG.md`.

1. Create a CurseForge API token in your CurseForge account settings (API tokens).
2. In the GitHub repo: **Settings > Secrets and variables > Actions >
   New repository secret**, name it `CF_API_KEY`, paste the token.
3. In **Settings > Actions > General > Workflow permissions**, choose
   **Read and write permissions**.
4. Check that `## X-Curse-Project-ID` in `Sightline.toc` matches the
   Project ID on your CurseForge page.

Watch the first automated release in the repo's **Actions** tab, and check
the uploaded file's game versions on CurseForge.

## Supported game versions

Retail (12.1.7, 12.1.5, 12.1.0), WoW: Forever, Mists Classic, Titan, TBC
Anniversary and Classic Era. When a patch changes the interface number, add it
to the `## Interface:` line.
