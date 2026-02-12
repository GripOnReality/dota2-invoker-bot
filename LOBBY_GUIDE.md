# 🎮 Invoker Bot v2.0 — Public Lobby PvP Guide

## ✅ Deployment Status: COMPLETE
All 15 files deployed to:
```
C:\Program Files (x86)\Steam\steamapps\common\dota 2 beta\game\dota\scripts\vscripts\bots\
```

---

## Step 1: Enable Console (ONE TIME SETUP)

You need the developer console to see the bot's real-time decision log.

1. Open **Steam** → Right-click **Dota 2** → **Properties**
2. In **Launch Options**, add:
   ```
   -console
   ```
3. Launch Dota 2
4. Press **`** (backtick key) to open/close the console in-game

---

## Step 2: Create the Public Lobby

1. Open Dota 2
2. **PLAY** → **Create Lobby** (bottom right) → **Create**
3. Configure the lobby:

| Setting | Value |
|---------|-------|
| **Server** | EU West, EU East, or US East |
| **Game Mode** | All Pick |
| **Lobby Visibility** | **Public** ← people can find and join! |
| **Enable Cheats** | No |
| **Fill Empty Slots** | Yes |
| **Bot Difficulty** | Unfair (best AI behavior) |

4. Click **Edit** on your team side
5. Pick a slot for yourself (you'll play a hero)
6. Leave at least 1 bot slot — the Invoker bot will fill it

---

## Step 3: Get Opponents

**Option A: Wait for random players**
- Public lobbies appear in the lobby browser
- Players looking for lobby games will join

**Option B: Share the lobby**
- Post in Dota 2 Discord servers:
  - [Official Dota 2 Discord](https://discord.gg/dota2)
  - r/DotA2 Discord
  - Regional Discords (EU, NA)
- Post on Reddit: r/DotA2 — "Custom bot test lobby, come play against an AI Invoker!"

**Option C: Invite friends**
- Invite friends to fill the enemy team

---

## Step 4: During the Game

### What the Bot Does
- **Picks Invoker** automatically → goes mid
- Other bot slots pick complementary heroes (Jugg, Tide, Lion, CM)
- Farms mid, harasses with Cold Snap
- Builds: Bottle → Null x2 → Boots → Midas → Travels → **Eul's** → Aghs → Blink → Refresher
- Uses **Eul's combo** for kills (Eul → SS → Meteor → Blast)
- Uses **one-shot Refresher combo** when fully itemized
- Tracks missing heroes, plays safe when ganked
- TPs to defend towers and join team fights

### What YOU Do
- Pick a hero that complements mid Invoker (carry, support, offlane)
- Watch the console (`~` key) for the bot's decision panel:

```
+=====================================================+
| INVOKER BOT v2.0 [PvP]           Time: 12:34       |
|-----------------------------------------------------|
| Mode: ATTACKING                                      |
| HP: 845/1200   Mana: 600/900                        |
| Gold: 3450                                           |
| Items: bottle, null_talisman, travel_boots, cyclone  |
|-----------------------------------------------------|
| Orbs: E-E-E (Fight damage)                          |
| Spell D: invoker_sun_strike                          |
| Spell F: invoker_chaos_meteor                        |
|-----------------------------------------------------|
| COMBO: EUL'S READY (876 dmg)                        |
|-----------------------------------------------------|
| MAP: 2 MISSING                                       |
| DANGER: ████████░░░░░░░░░░░░ MEDIUM (40%)           |
|-----------------------------------------------------|
| Next Item: blink (1300g away)                        |
| CS: 87 (7.2/min)                                     |
| KDA: 4/1/3                                           |
|-----------------------------------------------------|
| >> ★ EUL'S COMBO INITIATED ★ Target: npc_dota_...   |
+=====================================================+
```

### Performance Reports
Every 5 minutes, a summary prints to console:
```
+==================================================+
|   PERFORMANCE REPORT @ 15:00                      |
|--------------------------------------------------|
| Euls Combos: 3/5 kills (60%)                     |
| One-Shot Combos: 0/0 kills (0%)                  |
| SS Snipes: 1/3                                    |
|--------------------------------------------------|
| Ganks Dodged: 2                                   |
| Tower Dives Avoided: 1                            |
| Deaths under tower: 0                             |
| Deaths to gank: 1                                 |
|--------------------------------------------------|
| ITEM TIMINGS:                                     |
|   bottle @ 1:30                                   |
|   hand_of_midas @ 8:45                            |
|   travel_boots @ 14:20                            |
|   cyclone @ 17:10                                 |
+==================================================+
```

---

## Step 5: After the Game — What to Learn

### Review the console log for:

1. **Combo Success Rate** — If Eul's combos are failing, timing may need adjustment
2. **Death Patterns** — Were deaths from ganks? Tower dives? Bad fights?
3. **Item Timings** — Compare to pro Invoker timings:
   - Midas: 7-9 min (good), 10-12 min (okay), 13+ (bad)
   - Travels: 13-16 min
   - Eul's: 16-20 min
   - Aghs: 22-27 min
4. **CS/min** — Target 7+ in mid lane, 9+ with jungle
5. **Fight Decisions** — Did it fight when it shouldn't have? Miss kill opportunities?

### Things to improve after watching:
- If it dies to ganks → increase danger thresholds
- If combos miss → adjust spell timing delays
- If CS is low → improve last-hit thresholds
- If it doesn't fight enough → lower fight desire requirements
- If it feeds under towers → increase tower avoidance radius

---

## Troubleshooting

### "Bot doesn't pick Invoker"
- Make sure lobby has "Fill empty slots" enabled
- Bot scripts must be in the exact path above

### "Bot does nothing"
- Check console for Lua errors (red text)
- Make sure all 15 .lua files are deployed

### "Can't see console output"
- Add `-console` to Dota 2 launch options
- Press `~` (backtick) in-game to toggle console

### "Bot picks but stands still"
- Usually a Lua error — check console
- Try restarting the lobby

### "No one joins my lobby"
- Public lobbies take time to fill
- Post in Discord/Reddit for faster results
- Or invite friends to test first
