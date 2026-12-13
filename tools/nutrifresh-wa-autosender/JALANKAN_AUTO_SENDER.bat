@echo off
title NutriFresh Smart WA Auto-Sender (Anti-Blokir Meta)
cd /d "%~dp0"
echo ============================================================
echo   NUTRIFRESH SMART WA AUTO-SENDER (PC / LAPTOP WINDOWS)
echo ============================================================
where node >nul 2>&1
if errorlevel 1 (
  echo [ERROR] Node.js belum terpasang di PC ini!
  echo Silakan download ^& install Node.js LTS gratis di: https://nodejs.org/
  pause
  exit /b 1
)
if not exist "node_modules" (
  echo [SETUP PERTAMA KALI] Memasang modul Playwright ^& Supabase...
  call npm install
  call npx playwright install chromium
)
echo.
echo Menjalankan Smart Auto-Sender... Jangan tutup jendela ini selama antrean berjalan.
echo.
node sender.mjs
pause
