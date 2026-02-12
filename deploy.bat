@echo off
setlocal enabledelayedexpansion

echo.
echo  ========================================
echo   INVOKER BOT v2.0 [PvP] — DEPLOYER
echo  ========================================
echo.

:: Source directory (where this script lives)
set "SRC=%~dp0"

:: Dota 2 bots directory
set "DOTA_BOTS=C:\Program Files (x86)\Steam\steamapps\common\dota 2 beta\game\dota\scripts\vscripts\bots"

:: Check if Dota 2 exists
if not exist "%DOTA_BOTS%\.." (
    echo  [ERROR] Dota 2 not found at expected location!
    echo  Expected: %DOTA_BOTS%
    echo.
    echo  If Dota 2 is installed elsewhere, edit DOTA_BOTS in this script.
    pause
    exit /b 1
)

echo  Source:  %SRC%
echo  Target:  %DOTA_BOTS%
echo.

:: Create directories if needed
if not exist "%DOTA_BOTS%" mkdir "%DOTA_BOTS%"
if not exist "%DOTA_BOTS%\lib" mkdir "%DOTA_BOTS%\lib"
if not exist "%DOTA_BOTS%\heroes" mkdir "%DOTA_BOTS%\heroes"
if not exist "%DOTA_BOTS%\heroes\invoker" mkdir "%DOTA_BOTS%\heroes\invoker"

echo  [1/7] Copying root scripts...
copy /Y "%SRC%bot_generic.lua" "%DOTA_BOTS%\bot_generic.lua" >nul
copy /Y "%SRC%hero_selection.lua" "%DOTA_BOTS%\hero_selection.lua" >nul
copy /Y "%SRC%team_desires.lua" "%DOTA_BOTS%\team_desires.lua" >nul
copy /Y "%SRC%item_purchase_generic.lua" "%DOTA_BOTS%\item_purchase_generic.lua" >nul
copy /Y "%SRC%ability_item_usage_generic.lua" "%DOTA_BOTS%\ability_item_usage_generic.lua" >nul
echo         Done.

echo  [2/7] Copying lib/utils.lua...
copy /Y "%SRC%lib\utils.lua" "%DOTA_BOTS%\lib\utils.lua" >nul
echo         Done.

echo  [3/7] Copying lib/info_panel.lua...
copy /Y "%SRC%lib\info_panel.lua" "%DOTA_BOTS%\lib\info_panel.lua" >nul
echo         Done.

echo  [4/7] Copying lib/map_awareness.lua...
copy /Y "%SRC%lib\map_awareness.lua" "%DOTA_BOTS%\lib\map_awareness.lua" >nul
echo         Done.

echo  [5/7] Copying lib/game_logger.lua...
copy /Y "%SRC%lib\game_logger.lua" "%DOTA_BOTS%\lib\game_logger.lua" >nul
echo         Done.

echo  [6/7] Copying heroes/invoker/ modules...
copy /Y "%SRC%heroes\invoker\bot.lua" "%DOTA_BOTS%\heroes\invoker\bot.lua" >nul
copy /Y "%SRC%heroes\invoker\spells.lua" "%DOTA_BOTS%\heroes\invoker\spells.lua" >nul
copy /Y "%SRC%heroes\invoker\fighting.lua" "%DOTA_BOTS%\heroes\invoker\fighting.lua" >nul
copy /Y "%SRC%heroes\invoker\farming.lua" "%DOTA_BOTS%\heroes\invoker\farming.lua" >nul
copy /Y "%SRC%heroes\invoker\ability_usage.lua" "%DOTA_BOTS%\heroes\invoker\ability_usage.lua" >nul
copy /Y "%SRC%heroes\invoker\item_purchase.lua" "%DOTA_BOTS%\heroes\invoker\item_purchase.lua" >nul
echo         Done.

echo  [7/7] Verifying deployment...
set "FILE_COUNT=0"
for %%f in ("%DOTA_BOTS%\*.lua") do set /a FILE_COUNT+=1
for %%f in ("%DOTA_BOTS%\lib\*.lua") do set /a FILE_COUNT+=1
for %%f in ("%DOTA_BOTS%\heroes\invoker\*.lua") do set /a FILE_COUNT+=1

echo.
echo  ========================================
echo   DEPLOYMENT COMPLETE!
echo   %FILE_COUNT% files deployed.
echo  ========================================
echo.
echo  NEXT STEPS:
echo.
echo   1. Launch Dota 2
echo   2. Click PLAY ^> CREATE LOBBY
echo   3. Settings:
echo      - Server:     EU West / EU East / US East
echo      - Game Mode:  All Pick
echo      - Visibility: PUBLIC
echo      - Fill Bots:  YES ^> LOCAL BOTS (or leave "Default")
echo   4. Pick YOUR team slot (Radiant or Dire)
echo   5. Set bot difficulty to UNFAIR for best AI behavior
echo   6. Wait for real players to join the other team
echo      (or share lobby in Discord/Reddit)
echo   7. Start the game!
echo.
echo   The Invoker bot will auto-pick and go mid.
echo   Watch the console (toggle with -console launch option)
echo   for real-time decision logs.
echo.
echo   TIP: Add -console to Dota 2 launch options in Steam
echo        to see the bot's debug panel during the game.
echo.
pause
