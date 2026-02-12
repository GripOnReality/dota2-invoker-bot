# Dota 2 Invoker Bot — Valve Official Bot Scripting API

A comprehensive Invoker bot for Dota 2 using Valve's **official Lua Bot Scripting API**.
Runs in **bot matches only** — fully compliant with Valve's terms.

## Features

- **All 10 Invoker spells** with smart combo logic
- **Dynamic item builds** that adapt to enemy lineup
- **Farm optimization** — lane, jungle, stacking, rune control
- **Fight detection** — joins fights when the math says you win
- **HUD info panel** — prints bot state/decisions to console for debugging

## Installation

1. Navigate to your Dota 2 bot scripts folder:
   ```
   Steam\steamapps\common\dota 2 beta\game\dota\scripts\vscripts\bots\
   ```
2. Copy **all `.lua` files** and the `lib/` + `heroes/` folders into that directory.
3. Launch Dota 2 → Play → Custom Lobby → Fill with bots → Pick Invoker.
4. The bot will take over Invoker. Watch the console (`-console` launch option) for the info panel.

## File Structure

```
bots/
├── bot_generic.lua                  -- Routes hero to hero-specific file
├── item_purchase_generic.lua        -- Routes to hero-specific item logic
├── ability_item_usage_generic.lua   -- Routes to hero-specific ability logic
├── team_desires.lua                 -- Team-level macro decisions
│
├── heroes/
│   └── invoker/
│       ├── bot.lua                  -- Main Think() loop & mode selection
│       ├── item_purchase.lua        -- Dynamic item purchasing
│       ├── ability_usage.lua        -- Spell invocation & combo logic
│       ├── farming.lua              -- Farm pattern optimization
│       ├── fighting.lua             -- Fight evaluation & engagement
│       └── spells.lua               -- Invoker spell definitions & recipes
│
└── lib/
    ├── utils.lua                    -- Shared utility functions
    └── info_panel.lua               -- Console HUD / info panel
```

## Console Info Panel

Enable the Dota 2 console with `-console` launch option.
The bot prints a status block every few seconds:

```
╔══════════════════════════════════════╗
║  INVOKER BOT v1.0                    ║
║  Mode: FARMING   | HP: 780/1200      ║
║  Mana: 450/900   | Gold: 2340        ║
║  Items: Hand of Midas, Boots of Travel║
║  Active Orbs: E-E-E                  ║
║  Spell 1: Sun Strike  | Spell 2: Meteor║
║  Next Item: Aghanims Scepter (1200g) ║
║  Farm: 6.2 cs/min | KDA: 4/1/7      ║
║  Decision: Farming jungle (stacked)  ║
╚══════════════════════════════════════╝
```

## Customization

Edit `heroes/invoker/item_purchase.lua` to change item builds.
Edit `heroes/invoker/fighting.lua` to adjust fight aggression thresholds.
Edit `heroes/invoker/farming.lua` to change farm priorities.
