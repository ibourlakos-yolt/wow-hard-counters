# Hard Counters: Character Stats

A Hard Counters pack for the character sheet: attributes, melee, ranged, spell, defense, resistances, health and
mana, gear, and your stats against your target (or a level, a boss, a player picked on the tile). Ready-made boards for every class and role it can play (18, from Warrior (Tank) to Druid (Caster)). Any stat on a board, records with the buffs that made them, and, with history on, each stat level by
level. Its window is a character sheet laid out like a tabletop one (2026-12-17): a banner, then three pages:
abilities and combat, proficiencies (weapon skills, professions, armor, languages), allies and deeds (guild,
reputations, experience, the session). Built only on Hard Counters' public API.

- Design: [docs/DESIGN.md](docs/DESIGN.md)

Status: phase 1 built 2026-11-19 (live readings, no counters; DESIGN §8 "As built"). Depends on `../..` (the engine
at the repo root), which embeds LibGranaryDB. Ships in the Hard Counters bundle; MIT, © Yolt Labs (the repo's
`LICENSE`).

- Tests: `tools\test.ps1` (busted in WSL, on the real engine in `../..` (the engine at the repo root)); lint: `tools\lint.ps1`.
- Into the game: `tools\link.ps1` (a junction in WoW's AddOns folder), then a full game restart.
