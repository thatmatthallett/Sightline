# Sightline Threat Meters: notes for Claude

World of Warcraft addon by CronikCRS. Published on CurseForge as
"Sightline Threat Meters" (project 1833668). Built for healers, mainly on
**WoW: Forever** (a Midnight-based client), and loads on every live WoW version.

## Working with CronikCRS

- No em dashes, anywhere: code comments, docs, changelogs, chat.
- Never use their real name. Refer to them as CronikCRS.
- Prefer small, targeted edits over rewrites.
- CronikCRS is an experienced frontend/UI developer, newer to WoW addon Lua.
  Explain WoW-specific behavior plainly.
- CronikCRS tests in game and sends Lua error text or screenshots. Treat their in-game
  results as ground truth over assumptions or mock results.
- Keep `## Version:` and `CHANGELOG.md` in step. Only bump the version when
  CronikCRS asks.

## What it does

Two windows, a focus window and a target window. Each follows one rule:

- **Hostile unit:** read threat on that unit (`focus` / `target`).
- **Friendly unit:** read threat on what it targets (`focustarget` / `targettarget`).

Default rows: whoever has aggro (the mob's target) plus "You". Optional
per-window party/raid mode lists everyone on the threat list. Options window
(`/stm`), minimap button (LibDBIcon), Addon Compartment entry (retail/Forever),
test mode, and the `/stm probe` diagnostic.

## Forever secret values: confirmed in game, don't relearn these

On Midnight-based clients the game hands addons "secret values" in restricted
content. They can be passed to widgets (`StatusBar:SetValue`,
`FontString:SetText`/`SetFormattedText`) but can't be compared, used in math,
used as table keys, or tested for truthiness. Check with `issecretvalue(v)`
(nil on clients without secrets; the code's `isSecret` helper handles that).

Confirmed with `/stm probe` in Forever dungeons (Blackfathom Deeps):

- **Only your own `target` gets full threat details.** Its %, threat state and
  tanking flag are readable.
- **Secondhand units are hidden:** `focustarget` and `targettarget` threat
  values, states and names are all secret. Hiding depends on how the mob is
  reached, not on whether it's a boss or trash.
- **Even direct `target`'s name is secret** in dungeons, and `UnitIsUnit(x,
  "targettarget")`-style checks are secret too.
- **Nameplate route is closed.** `C_NamePlate.GetNamePlateForUnit("focustarget")`
  errors with "Target-of-target unit tokens are not allowed for this call", and
  threat read through `nameplateN` tokens is secret.
- **Roles are readable:** `UnitGroupRolesAssigned` works for all party members.
- **`UnitIsUnit` can return nil** (not false, not secret) for some party
  members. Always coerce to a plain boolean (see `unitIs`). A nil/false mix
  broke the party sort once (fixed in 1.0.1).
- Threat data only exists once *you* are on the mob's threat list (true on
  every client): a healer sees nothing until their first heal.

Resulting behavior on hidden mobs: bars and % still show (secret passed to
widgets), party lists sort by role (aggro unknown), % text stays white, no
aggro marker. CronikCRS accepted these as limitations. Don't re-propose marking the
aggro row by position.

## Rules this code follows (each was a real bug or near miss)

- Wrap every threat/unit API read in `pcall`, and check `isSecret` before any
  comparison, math, `tostring`, or boolean test.
- Never call `SetText` on a FontString before it has a font. The game throws
  "Font not set". Set fonts in `styleRow`, then text.
- Functions used by options controls must be defined (or forward-declared
  `local`) before the control is created, or they resolve as nil globals.
- Keep UI fallbacks for older clients: modern menu (`MenuUtil`) vs. a
  click-to-cycle button, `ColorPickerFrame:SetupColorPickerAndShow` vs. the old
  field-based picker, `Settings` vs. `InterfaceOptions_AddCategory`.
- Defaults that changed for existing users need a one-time migration in
  `loadSettings` (see `minimapDefaultSet`, `maxRows` clamp, FocusThreatDB).

## Tests

`python tests/run_tests.py` (needs `pip install lupa`). The tests load the
`.toc` files in order into Lua with a WoW API mock. The mock enforces real game
rules found the hard way: FontString text needs a font; frames track parents;
named frames become globals; `Create*` methods return objects. When the game
surprises us, add the behavior to the mock and a test that fails on the old
code. Run the tests before handing CronikCRS any change.

## Project history

Started as "FocusThreat" and was renamed to Sightline. Settings migrate from
`FocusThreatDB` once. The `.toc` still lists `FocusThreatDB` so that
migration works when someone copies their old saved-variables file over.
