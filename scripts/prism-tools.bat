@echo off
chcp 65001 >nul
setlocal EnableExtensions
title PRISM DOWNLOAD MANAGER - Unified Build, Test ^& Cleanup Tools
color 0b

:: Auto-detect repository root (works from either repo root or scripts\ folder)
set "REPO_ROOT=%~dp0"
if "%REPO_ROOT:~-1%"=="\" set "REPO_ROOT=%REPO_ROOT:~0,-1%"
if not exist "%REPO_ROOT%\Cargo.toml" goto CHECK_PARENT_ROOT
goto ROOT_READY

:CHECK_PARENT_ROOT
if exist "%REPO_ROOT%\..\Cargo.toml" for %%I in ("%REPO_ROOT%\..") do set "REPO_ROOT=%%~fI"

:ROOT_READY
cd /d "%REPO_ROOT%"
if not exist "%REPO_ROOT%\Cargo.toml" (
    color 0c
    echo [ERROR] Could not locate Cargo.toml in %REPO_ROOT%!
    pause
    exit /b 1
)

:: Check required tools
set "HAS_CARGO=OK"
set "HAS_NODE=OK"
where cargo >nul 2>nul
if errorlevel 1 set "HAS_CARGO=MISSING"
where node >nul 2>nul
if errorlevel 1 set "HAS_NODE=MISSING"

:MAIN_MENU
cls
color 0b
title PRISM DOWNLOAD MANAGER - Unified Build, Test ^& Cleanup Tools
echo ==============================================================================
echo           PRISM DOWNLOAD MANAGER - Build, Test ^& Cleanup Tools (Win x64)
echo ==============================================================================
echo  Project Root : %REPO_ROOT%
echo  Rust / Cargo : %HAS_CARGO%    ^|    Node.js / npm : %HAS_NODE%
echo ==============================================================================
echo.
echo  [1] One-Time Setup                 (npm ci for app ^& extension)
echo  [2] Run Dev App (Tauri)            (Hot-reload desktop app: sidecar + Vite + Tauri)
echo  [3] Run UI Preview Only            (Browser demo at http://localhost:1420)
echo  [4] Tests ^& Code Checks            (Aparat/Video, Workspace, Clippy, App/Ext)
echo  [5] Build Windows x64 Release      (NSIS .exe, MSI .msi, Portable .zip, Extension)
echo  [6] Clean Build, Test ^& Temp Files (Show sizes, Quick Clean, cargo clean, Deep Clean)
echo  [7] Git ^& GitHub Management        (Commit, Push, Branches, Upstream Sync, Stash)
echo  [0] Exit
echo.
set "CHOICE="
set /p CHOICE="Please select an option (0-7): "

if "%CHOICE%"=="1" goto RUN_SETUP
if "%CHOICE%"=="2" goto RUN_DEV
if "%CHOICE%"=="3" goto RUN_UI_DEV
if "%CHOICE%"=="4" goto TEST_MENU
if "%CHOICE%"=="5" goto BUILD_MENU
if "%CHOICE%"=="6" goto CLEAN_MENU
if "%CHOICE%"=="7" goto GIT_MENU
if "%CHOICE%"=="0" goto EXIT_APP
goto MAIN_MENU

:: ============================================================================
:: [1] One-Time Setup
:: ============================================================================
:RUN_SETUP
cls
echo ==============================================================================
echo  PRISM - One-Time Setup (npm ci for app ^& extension)
echo ==============================================================================
echo.
call :REQUIRE_NODE
if errorlevel 1 goto MAIN_MENU

echo [1/2] Installing app dependencies...
call npm ci --prefix "%REPO_ROOT%\app"
if errorlevel 1 goto OP_FAIL

echo.
echo [2/2] Installing extension dependencies...
call npm ci --prefix "%REPO_ROOT%\extension"
if errorlevel 1 goto OP_FAIL

echo.
echo [SUCCESS] Setup complete!
pause
goto MAIN_MENU

:: ============================================================================
:: [2] Run Dev App (Tauri)
:: ============================================================================
:RUN_DEV
cls
echo ==============================================================================
echo  PRISM - Run Desktop App in Dev Mode (Tauri + Hot Reload)
echo ==============================================================================
echo.
call :REQUIRE_CARGO
if errorlevel 1 goto MAIN_MENU
call :REQUIRE_NODE
if errorlevel 1 goto MAIN_MENU
call :ENSURE_APP_MODULES
if errorlevel 1 goto MAIN_MENU
call :ENSURE_EXTENSION_BUILT
if errorlevel 1 goto MAIN_MENU

echo Starting Prism (sidecar + Vite + Tauri)...
echo Press Ctrl+C to stop.
echo.
pushd "%REPO_ROOT%\app"
call npm run tauri:dev
popd
echo.
pause
goto MAIN_MENU

:: ============================================================================
:: [3] Run UI Preview Only
:: ============================================================================
:RUN_UI_DEV
cls
echo ==============================================================================
echo  PRISM - UI Preview Only (Browser at http://localhost:1420)
echo ==============================================================================
echo.
call :REQUIRE_NODE
if errorlevel 1 goto MAIN_MENU
call :ENSURE_APP_MODULES
if errorlevel 1 goto MAIN_MENU

pushd "%REPO_ROOT%\app"
call npm run dev
popd
echo.
pause
goto MAIN_MENU

:: ============================================================================
:: [4] Tests & Code Checks Submenu
:: ============================================================================
:TEST_MENU
cls
color 0b
title PRISM - Tests ^& Code Checks
echo ==============================================================================
echo                     PRISM - Tests ^& Code Checks
echo ==============================================================================
echo.
echo  [1] Quick Video ^& Aparat Tests     (prism-video + prism-core capture)
echo  [2] All Rust Workspace Tests       (cargo test --workspace --exclude prism-app)
echo  [3] Rust Clippy Check              (cargo clippy --workspace --all-targets)
echo  [4] App ^& Extension Tests + Types  (vitest + tsc in app ^& extension)
echo  [5] Full Test Suite (Rust + UI)    (All Rust tests + App + Extension)
echo  [0] Back to Main Menu
echo.
set "TCHOICE="
set /p TCHOICE="Please select an option (0-5): "

if "%TCHOICE%"=="1" goto TEST_QUICK
if "%TCHOICE%"=="2" goto TEST_RUST_ALL
if "%TCHOICE%"=="3" goto TEST_CLIPPY
if "%TCHOICE%"=="4" goto TEST_JS
if "%TCHOICE%"=="5" goto TEST_FULL
if "%TCHOICE%"=="0" goto MAIN_MENU
goto TEST_MENU

:TEST_QUICK
cls
echo ==============================================================================
echo  PRISM - Quick Video ^& Aparat Tests
echo ==============================================================================
echo.
call :REQUIRE_CARGO
if errorlevel 1 goto TEST_MENU

echo [1/2] Running prism-video unit tests...
cargo test -p prism-video --lib
if errorlevel 1 goto TEST_FAIL

echo.
echo [2/2] Running prism-core capture unit tests...
cargo test -p prism-core --lib manager::capture
if errorlevel 1 goto TEST_FAIL

echo.
echo [SUCCESS] Quick Video ^& Aparat tests passed!
pause
goto TEST_MENU

:TEST_RUST_ALL
cls
echo ==============================================================================
echo  PRISM - All Rust Workspace Tests
echo ==============================================================================
echo.
call :REQUIRE_CARGO
if errorlevel 1 goto TEST_MENU

cargo test --workspace --exclude prism-app
if errorlevel 1 goto TEST_FAIL

echo.
echo [SUCCESS] All Rust workspace tests passed!
pause
goto TEST_MENU

:TEST_CLIPPY
cls
echo ==============================================================================
echo  PRISM - Rust Clippy Lint Check
echo ==============================================================================
echo.
call :REQUIRE_CARGO
if errorlevel 1 goto TEST_MENU

cargo clippy --workspace --all-targets -- -D warnings
if errorlevel 1 goto TEST_FAIL

echo.
echo [SUCCESS] Clippy check passed with zero warnings!
pause
goto TEST_MENU

:TEST_JS
cls
echo ==============================================================================
echo  PRISM - App ^& Extension Tests + Typecheck
echo ==============================================================================
echo.
call :REQUIRE_NODE
if errorlevel 1 goto TEST_MENU
call :ENSURE_APP_MODULES
if errorlevel 1 goto TEST_MENU
call :ENSURE_EXT_MODULES
if errorlevel 1 goto TEST_MENU

echo [1/4] App unit tests...
call npm test --prefix "%REPO_ROOT%\app"
if errorlevel 1 goto TEST_FAIL

echo [2/4] App TypeScript typecheck...
call npm run typecheck --prefix "%REPO_ROOT%\app"
if errorlevel 1 goto TEST_FAIL

echo [3/4] Extension unit tests (includes video-sites sync check)...
call npm test --prefix "%REPO_ROOT%\extension"
if errorlevel 1 goto TEST_FAIL

echo [4/4] Extension TypeScript typecheck...
call npm run typecheck --prefix "%REPO_ROOT%\extension"
if errorlevel 1 goto TEST_FAIL

echo.
echo [SUCCESS] App ^& Extension tests and typechecks passed!
pause
goto TEST_MENU

:TEST_FULL
cls
echo ==============================================================================
echo  PRISM - Full Test Suite (Rust + App + Extension)
echo ==============================================================================
echo.
call :REQUIRE_CARGO
if errorlevel 1 goto TEST_MENU
call :REQUIRE_NODE
if errorlevel 1 goto TEST_MENU
call :ENSURE_APP_MODULES
if errorlevel 1 goto TEST_MENU
call :ENSURE_EXT_MODULES
if errorlevel 1 goto TEST_MENU

echo [1/3] Rust workspace tests...
cargo test --workspace --exclude prism-app
if errorlevel 1 goto TEST_FAIL

echo [2/3] App tests ^& typecheck...
call npm test --prefix "%REPO_ROOT%\app"
if errorlevel 1 goto TEST_FAIL
call npm run typecheck --prefix "%REPO_ROOT%\app"
if errorlevel 1 goto TEST_FAIL

echo [3/3] Extension tests ^& typecheck...
call npm test --prefix "%REPO_ROOT%\extension"
if errorlevel 1 goto TEST_FAIL
call npm run typecheck --prefix "%REPO_ROOT%\extension"
if errorlevel 1 goto TEST_FAIL

echo.
echo [SUCCESS] Full test suite passed!
pause
goto TEST_MENU

:TEST_FAIL
color 0c
echo.
echo [ERROR] One or more checks failed. Review the output above.
pause
goto TEST_MENU

:: ============================================================================
:: [5] Build Windows x64 Release Submenu
:: ============================================================================
:BUILD_MENU
cls
color 0b
title PRISM - Build Windows x64 Release
echo ==============================================================================
echo                   PRISM - Build Windows x64 Release
echo ==============================================================================
echo  Output folders:
echo   - Installers : target\release\bundle\{nsis,msi}\
echo   - Portable   : packaging\out\Prism-^<ver^>-windows-x64-portable.zip
echo   - Extension  : extension\build\{chromium,firefox}\
echo ==============================================================================
echo.
echo  [1] Build ALL Windows x64 Outputs  (Extension + NSIS .exe + MSI .msi + Portable .zip)
echo  [2] Build NSIS Installer Only      (Prism_^<ver^>_x64-setup.exe)
echo  [3] Build MSI Installer Only       (Prism_^<ver^>_x64_en-US.msi)
echo  [4] Build Portable ZIP             (Builds release if needed + make-portable.ps1)
echo  [5] Build Browser Extension Only   (extension\build\{chromium,firefox})
echo  [6] Open Output Folders in Explorer
echo  [0] Back to Main Menu
echo.
set "BCHOICE="
set /p BCHOICE="Please select an option (0-6): "

if "%BCHOICE%"=="1" goto BUILD_WIN_ALL
if "%BCHOICE%"=="2" goto BUILD_WIN_NSIS
if "%BCHOICE%"=="3" goto BUILD_WIN_MSI
if "%BCHOICE%"=="4" goto BUILD_WIN_PORTABLE
if "%BCHOICE%"=="5" goto BUILD_EXT
if "%BCHOICE%"=="6" goto OPEN_OUTPUTS
if "%BCHOICE%"=="0" goto MAIN_MENU
goto BUILD_MENU

:BUILD_WIN_ALL
cls
echo ==============================================================================
echo  PRISM - Building ALL Windows x64 Release Artifacts
echo ==============================================================================
echo.
call :REQUIRE_CARGO
if errorlevel 1 goto BUILD_MENU
call :REQUIRE_NODE
if errorlevel 1 goto BUILD_MENU
call :ENSURE_APP_MODULES
if errorlevel 1 goto BUILD_MENU
call :ENSURE_EXT_MODULES
if errorlevel 1 goto BUILD_MENU

echo [1/3] Building browser extension...
call npm run build --prefix "%REPO_ROOT%\extension"
if errorlevel 1 goto BUILD_FAIL

echo.
echo [2/3] Building Tauri Windows x64 bundles (sidecar + UI + NSIS + MSI)...
pushd "%REPO_ROOT%\app"
call npm run tauri:build
if errorlevel 1 (
    popd
    goto BUILD_FAIL
)
popd

echo.
echo [3/3] Packaging Windows x64 Portable ZIP...
powershell -NoProfile -ExecutionPolicy Bypass -File "%REPO_ROOT%\scripts\make-portable.ps1"
if errorlevel 1 goto BUILD_FAIL

echo.
echo [SUCCESS] Windows x64 Release build complete!
call :SHOW_RELEASE_ARTIFACTS
pause
goto BUILD_MENU

:BUILD_WIN_NSIS
cls
echo ==============================================================================
echo  PRISM - Building Windows x64 NSIS Installer (.exe)
echo ==============================================================================
echo.
call :REQUIRE_CARGO
if errorlevel 1 goto BUILD_MENU
call :REQUIRE_NODE
if errorlevel 1 goto BUILD_MENU
call :ENSURE_APP_MODULES
if errorlevel 1 goto BUILD_MENU
call :ENSURE_EXTENSION_BUILT
if errorlevel 1 goto BUILD_FAIL

pushd "%REPO_ROOT%\app"
call npm run build:sidecar
if errorlevel 1 (
    popd
    goto BUILD_FAIL
)
call npx tauri build --bundles nsis
if errorlevel 1 (
    popd
    goto BUILD_FAIL
)
popd

echo.
echo [SUCCESS] NSIS installer built!
call :SHOW_RELEASE_ARTIFACTS
pause
goto BUILD_MENU

:BUILD_WIN_MSI
cls
echo ==============================================================================
echo  PRISM - Building Windows x64 MSI Installer (.msi)
echo ==============================================================================
echo.
call :REQUIRE_CARGO
if errorlevel 1 goto BUILD_MENU
call :REQUIRE_NODE
if errorlevel 1 goto BUILD_MENU
call :ENSURE_APP_MODULES
if errorlevel 1 goto BUILD_MENU
call :ENSURE_EXTENSION_BUILT
if errorlevel 1 goto BUILD_FAIL

pushd "%REPO_ROOT%\app"
call npm run build:sidecar
if errorlevel 1 (
    popd
    goto BUILD_FAIL
)
call npx tauri build --bundles msi
if errorlevel 1 (
    popd
    goto BUILD_FAIL
)
popd

echo.
echo [SUCCESS] MSI installer built!
call :SHOW_RELEASE_ARTIFACTS
pause
goto BUILD_MENU

:BUILD_WIN_PORTABLE
cls
echo ==============================================================================
echo  PRISM - Building Windows x64 Portable ZIP
echo ==============================================================================
echo.
call :REQUIRE_CARGO
if errorlevel 1 goto BUILD_MENU
call :REQUIRE_NODE
if errorlevel 1 goto BUILD_MENU

if not exist "%REPO_ROOT%\target\release\prism.exe" (
    echo [INFO] Release binary not found yet. Building release first...
    call :ENSURE_APP_MODULES
    if errorlevel 1 goto BUILD_MENU
    call :ENSURE_EXTENSION_BUILT
    if errorlevel 1 goto BUILD_FAIL
    pushd "%REPO_ROOT%\app"
    call npm run build:sidecar
    if errorlevel 1 (
        popd
        goto BUILD_FAIL
    )
    call npx tauri build --no-bundle
    if errorlevel 1 (
        popd
        goto BUILD_FAIL
    )
    popd
)

echo Packaging Portable ZIP...
powershell -NoProfile -ExecutionPolicy Bypass -File "%REPO_ROOT%\scripts\make-portable.ps1"
if errorlevel 1 goto BUILD_FAIL

echo.
echo [SUCCESS] Portable ZIP created!
call :SHOW_RELEASE_ARTIFACTS
pause
goto BUILD_MENU

:BUILD_EXT
cls
echo ==============================================================================
echo  PRISM - Building Browser Extension (Chromium ^& Firefox)
echo ==============================================================================
echo.
call :REQUIRE_NODE
if errorlevel 1 goto BUILD_MENU
call :ENSURE_EXT_MODULES
if errorlevel 1 goto BUILD_MENU

call npm run build --prefix "%REPO_ROOT%\extension"
if errorlevel 1 goto BUILD_FAIL

echo.
echo [SUCCESS] Extension built in extension\build\
pause
goto BUILD_MENU

:OPEN_OUTPUTS
if exist "%REPO_ROOT%\target\release\bundle" start "" "%REPO_ROOT%\target\release\bundle"
if exist "%REPO_ROOT%\packaging\out" start "" "%REPO_ROOT%\packaging\out"
if not exist "%REPO_ROOT%\target\release\bundle" if not exist "%REPO_ROOT%\packaging\out" (
    echo [INFO] No release output folders found yet. Build a release first.
    pause
)
goto BUILD_MENU

:BUILD_FAIL
color 0c
echo.
echo [ERROR] Build failed. Review the errors above.
pause
goto BUILD_MENU

:: ============================================================================
:: [6] Clean Build, Test & Temp Files Submenu
:: ============================================================================
:CLEAN_MENU
cls
color 0e
title PRISM - Clean Build, Test ^& Temp Files
echo ==============================================================================
echo                 PRISM - Clean Build, Test ^& Temp Files
echo ==============================================================================
echo.
echo  Calculating current cache / artifact sizes...
powershell -NoProfile -Command ^
  "$paths = @(" ^
  "  @{ Name='Rust Debug Build   (target\debug)';        Path='target\debug' }," ^
  "  @{ Name='Rust Release Build (target\release)';      Path='target\release' }," ^
  "  @{ Name='App Dist           (app\dist)';            Path='app\dist' }," ^
  "  @{ Name='Extension Build    (extension\build)';     Path='extension\build' }," ^
  "  @{ Name='Portable Out       (packaging\out)';       Path='packaging\out' }," ^
  "  @{ Name='App node_modules   (app\node_modules)';    Path='app\node_modules' }," ^
  "  @{ Name='Ext node_modules   (extension\node_modules)'; Path='extension\node_modules' }" ^
  ");" ^
  "foreach ($p in $paths) {" ^
  "  $full = Join-Path $env:REPO_ROOT $p.Path;" ^
  "  if (Test-Path $full) {" ^
  "    $bytes = (Get-ChildItem $full -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum;" ^
  "    if (-not $bytes) { $bytes = 0 };" ^
  "    $mb = [math]::Round($bytes / 1MB, 1);" ^
  "    Write-Host ('  - ' + $p.Name.PadRight(48) + ': ' + $mb + ' MB') -ForegroundColor Yellow;" ^
  "  } else {" ^
  "    Write-Host ('  - ' + $p.Name.PadRight(48) + ': (not present)') -ForegroundColor DarkGray;" ^
  "  }" ^
  "};" ^
  "$tmp = @(Get-ChildItem $env:TEMP -Filter 'prism-*' -Force -ErrorAction SilentlyContinue);" ^
  "Write-Host ('  - Temp prism-* files (%TEMP%)'.PadRight(52) + ': ' + $tmp.Count + ' item(s)') -ForegroundColor Cyan;"
echo.
echo  [1] Quick Clean (Debug + Dist + Temp)  - Removes target\debug, app\dist, extension\build,
echo                                           packaging\out, sidecar binaries ^& %%TEMP%%\prism-*
echo                                           (KEEPS target\release ^& node_modules)
echo  [2] Clean All Rust Artifacts           - Runs 'cargo clean' (removes entire target\)
echo  [3] Clean Temp ^& Test Files Only       - Removes %%TEMP%%\prism-*, *.tmp, *.log
echo  [4] Deep Clean EVERYTHING              - Removes target\, dist, build, out, node_modules ^& temp
echo  [0] Back to Main Menu
echo.
set "CCHOICE="
set /p CCHOICE="Please select an option (0-4): "

if "%CCHOICE%"=="1" goto CLEAN_QUICK
if "%CCHOICE%"=="2" goto CLEAN_CARGO
if "%CCHOICE%"=="3" goto CLEAN_TEMP
if "%CCHOICE%"=="4" goto CLEAN_DEEP
if "%CCHOICE%"=="0" goto MAIN_MENU
goto CLEAN_MENU

:CLEAN_QUICK
echo.
echo [INFO] Cleaning debug build, dist, staging, and temp files...
taskkill /F /IM prism.exe >nul 2>&1
taskkill /F /IM prism-native-host.exe >nul 2>&1
powershell -NoProfile -Command ^
  "$targets = @('target\debug', 'app\dist', 'extension\build', 'packaging\out');" ^
  "foreach ($t in $targets) {" ^
  "  $full = Join-Path $env:REPO_ROOT $t;" ^
  "  if (Test-Path $full) { Remove-Item $full -Recurse -Force -ErrorAction SilentlyContinue; Write-Host ('[CLEANED] ' + $t) -ForegroundColor Green }" ^
  "};" ^
  "Get-ChildItem (Join-Path $env:REPO_ROOT 'app\src-tauri\binaries') -Filter '*.exe' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue;" ^
  "Get-ChildItem $env:TEMP -Filter 'prism-*' -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue;" ^
  "Write-Host '[CLEANED] Temp prism-* files and staged sidecar binaries.' -ForegroundColor Green;"
echo.
echo [SUCCESS] Quick clean complete!
pause
goto CLEAN_MENU

:CLEAN_CARGO
echo.
call :REQUIRE_CARGO
if errorlevel 1 goto CLEAN_MENU
taskkill /F /IM prism.exe >nul 2>&1
taskkill /F /IM prism-native-host.exe >nul 2>&1
echo Running cargo clean...
cargo clean
echo.
echo [SUCCESS] Entire target\ directory removed!
pause
goto CLEAN_MENU

:CLEAN_TEMP
echo.
echo Cleaning %%TEMP%%\prism-* and temporary test files...
powershell -NoProfile -Command ^
  "$items = @(Get-ChildItem $env:TEMP -Filter 'prism-*' -Force -ErrorAction SilentlyContinue);" ^
  "foreach ($i in $items) { Remove-Item $i.FullName -Recurse -Force -ErrorAction SilentlyContinue };" ^
  "Write-Host ('[CLEANED] Removed ' + $items.Count + ' item(s) from %TEMP%.') -ForegroundColor Green;" ^
  "Get-ChildItem $env:REPO_ROOT -Include '*.tmp','*.bak' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue;"
echo.
echo [SUCCESS] Temp files cleaned!
pause
goto CLEAN_MENU

:CLEAN_DEEP
echo.
set "DEEP_CONF="
set /p DEEP_CONF="Type CLEAN to remove target\, node_modules\, dist, build, out, and temp files: "
if /i not "%DEEP_CONF%"=="CLEAN" (
    echo [CANCELLED] Nothing was deleted.
    pause
    goto CLEAN_MENU
)
taskkill /F /IM prism.exe >nul 2>&1
taskkill /F /IM prism-native-host.exe >nul 2>&1
powershell -NoProfile -Command ^
  "$targets = @('target', 'app\dist', 'app\node_modules', 'extension\build', 'extension\node_modules', 'packaging\out');" ^
  "foreach ($t in $targets) {" ^
  "  $full = Join-Path $env:REPO_ROOT $t;" ^
  "  if (Test-Path $full) { Write-Host ('Removing ' + $t + '...') -ForegroundColor Yellow; Remove-Item $full -Recurse -Force -ErrorAction SilentlyContinue }" ^
  "};" ^
  "Get-ChildItem (Join-Path $env:REPO_ROOT 'app\src-tauri\binaries') -Filter '*.exe' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue;" ^
  "Get-ChildItem $env:TEMP -Filter 'prism-*' -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue;" ^
  "Write-Host '[SUCCESS] Deep clean complete!' -ForegroundColor Green;"
echo.
pause
goto CLEAN_MENU

:: ============================================================================
:: [7] Git & GitHub Management Submenu
:: ============================================================================
:GIT_MENU
cls
color 0b
title PRISM - Git ^& GitHub Management
where git >nul 2>nul
if errorlevel 1 (
    color 0c
    echo [ERROR] git is not installed or not in PATH!
    echo Install Git from: https://git-scm.com/download/win
    pause
    goto MAIN_MENU
)
set "CUR_BRANCH=(not a git repo)"
set "CUR_ORIGIN=(none)"
set "CUR_UPSTREAM=(not configured)"
if exist "%REPO_ROOT%\.git" (
    for /f "usebackq delims=" %%B in (`git rev-parse --abbrev-ref HEAD 2^>nul`) do set "CUR_BRANCH=%%B"
    for /f "usebackq delims=" %%R in (`git remote get-url origin 2^>nul`) do set "CUR_ORIGIN=%%R"
    for /f "usebackq delims=" %%U in (`git remote get-url upstream 2^>nul`) do set "CUR_UPSTREAM=%%U"
)
echo ==============================================================================
echo                    PRISM - Git ^& GitHub Management
echo ==============================================================================
echo  Branch   : %CUR_BRANCH%
echo  Origin   : %CUR_ORIGIN%
echo  Upstream : %CUR_UPSTREAM%
echo ==============================================================================
echo.
echo  --- Status ^& History ---
echo  [1] Status, Diff ^& Recent Commits  (git status, diff --stat, last 10 commits)
echo.
echo  --- Commit ^& Sync ---
echo  [2] Stage All ^& Commit             (git add -A + git commit -m)
echo  [3] Commit ^& Push (All-in-One)     (git add -A + commit + push -u origin)
echo  [4] Push Current Branch            (git push -u origin %CUR_BRANCH%)
echo  [5] Fetch ^& Pull                   (git fetch --all --prune + git pull)
echo.
echo  --- Branch Management ---
echo  [6] List All Branches              (local ^& remote branches)
echo  [7] Create ^& Switch to New Branch  (git checkout -b ^<name^>)
echo  [8] Switch Branch                  (git checkout ^<name^>)
echo  [9] Delete Local Branch            (git branch -d ^<name^>)
echo.
echo  --- Repository ^& Stash ---
echo  [10] Register / Change Remote Repo (git init if needed + set/add origin URL)
echo  [11] Stash Changes                 (save / pop / list stashes)
echo.
echo  --- Upstream Sync (FortoGraphy/prism-download-manager) ---
echo  [12] Sync with Upstream ^& Rebase   (update main + replay 'custom' commits)
echo  [13] Continue / Abort Rebase       (finish or cancel after resolving conflicts)
echo  [0] Back to Main Menu
echo.
set "GCHOICE="
set /p GCHOICE="Please select an option (0-13): "

if "%GCHOICE%"=="1" goto GIT_INFO
if "%GCHOICE%"=="2" goto GIT_COMMIT
if "%GCHOICE%"=="3" goto GIT_COMMIT_PUSH
if "%GCHOICE%"=="4" goto GIT_PUSH
if "%GCHOICE%"=="5" goto GIT_PULL
if "%GCHOICE%"=="6" goto GIT_BRANCH_LIST
if "%GCHOICE%"=="7" goto GIT_BRANCH_NEW
if "%GCHOICE%"=="8" goto GIT_BRANCH_SWITCH
if "%GCHOICE%"=="9" goto GIT_BRANCH_DELETE
if "%GCHOICE%"=="10" goto GIT_SET_REMOTE
if "%GCHOICE%"=="11" goto GIT_STASH
if "%GCHOICE%"=="12" goto GIT_SYNC_UPSTREAM
if "%GCHOICE%"=="13" goto GIT_REBASE_CTRL
if "%GCHOICE%"=="0" goto MAIN_MENU
goto GIT_MENU

:GIT_INFO
cls
echo ==============================================================================
echo  PRISM - Git Status, Diff ^& Recent Commits
echo ==============================================================================
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU
git status -sb
echo.
echo --- Modified Files (diff --stat) ---
git --no-pager diff --stat
echo.
echo --- Remotes ---
git remote -v
echo.
echo --- Last 10 Commits ---
git --no-pager log -n 10 --oneline --graph --decorate
echo.
pause
goto GIT_MENU

:GIT_COMMIT
cls
echo ==============================================================================
echo  PRISM - Stage All ^& Commit
echo ==============================================================================
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU
git status -sb
echo.
set "COMMIT_MSG="
set /p COMMIT_MSG="Enter commit message (or Enter to cancel): "
if "%COMMIT_MSG%"=="" goto GIT_MENU
git add -A
git commit -m "%COMMIT_MSG%"
echo.
pause
goto GIT_MENU

:GIT_COMMIT_PUSH
cls
echo ==============================================================================
echo  PRISM - Stage All, Commit ^& Push (%CUR_BRANCH%)
echo ==============================================================================
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU
git status -sb
echo.
set "COMMIT_MSG="
set /p COMMIT_MSG="Enter commit message (or Enter to cancel): "
if "%COMMIT_MSG%"=="" goto GIT_MENU
echo.
echo [1/3] Staging all changes...
git add -A
echo [2/3] Committing...
git commit -m "%COMMIT_MSG%"
if errorlevel 1 (
    echo.
    echo [WARN] Commit did not complete ^(maybe nothing to commit^).
    pause
    goto GIT_MENU
)
echo [3/3] Pushing branch '%CUR_BRANCH%' to origin...
git push -u origin "%CUR_BRANCH%"
echo.
pause
goto GIT_MENU

:GIT_PUSH
cls
echo ==============================================================================
echo  PRISM - Push Current Branch (%CUR_BRANCH%)
echo ==============================================================================
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU
echo Pushing '%CUR_BRANCH%' to origin...
git push -u origin "%CUR_BRANCH%"
echo.
pause
goto GIT_MENU

:GIT_PULL
cls
echo ==============================================================================
echo  PRISM - Fetch All ^& Pull Current Branch (%CUR_BRANCH%)
echo ==============================================================================
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU
echo [1/2] Fetching all remotes...
git fetch --all --prune
echo [2/2] Pulling '%CUR_BRANCH%'...
git pull
echo.
pause
goto GIT_MENU

:GIT_BRANCH_LIST
cls
echo ==============================================================================
echo  PRISM - Git Branches (Local ^& Remote)
echo ==============================================================================
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU
git branch -a -vv
echo.
pause
goto GIT_MENU

:GIT_BRANCH_NEW
cls
echo ==============================================================================
echo  PRISM - Create ^& Switch to New Branch
echo ==============================================================================
echo  Current branch: %CUR_BRANCH%
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU
set "NEW_BR="
set /p NEW_BR="Enter new branch name (e.g. feat/aparat-jalali) [Enter to cancel]: "
if "%NEW_BR%"=="" goto GIT_MENU
git checkout -b "%NEW_BR%"
echo.
pause
goto GIT_MENU

:GIT_BRANCH_SWITCH
cls
echo ==============================================================================
echo  PRISM - Switch Branch
echo ==============================================================================
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU
echo Available branches:
git branch -a
echo.
set "SW_BR="
set /p SW_BR="Enter branch name to switch to [Enter to cancel]: "
if "%SW_BR%"=="" goto GIT_MENU
git checkout "%SW_BR%"
echo.
pause
goto GIT_MENU

:GIT_BRANCH_DELETE
cls
echo ==============================================================================
echo  PRISM - Delete Local Branch
echo ==============================================================================
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU
git branch
echo.
set "DEL_BR="
set /p DEL_BR="Enter local branch name to delete [Enter to cancel]: "
if "%DEL_BR%"=="" goto GIT_MENU
if /i "%DEL_BR%"=="%CUR_BRANCH%" (
    color 0c
    echo [ERROR] Cannot delete the currently checked-out branch '%CUR_BRANCH%'. Switch first.
    pause
    goto GIT_MENU
)
git branch -d "%DEL_BR%"
if not errorlevel 1 goto GIT_BRANCH_DELETE_DONE
echo.
set "FORCE_DEL="
set /p FORCE_DEL="Branch is not fully merged. Force delete with -D? (Y/N): "
if /i "%FORCE_DEL%"=="Y" git branch -D "%DEL_BR%"
:GIT_BRANCH_DELETE_DONE
echo.
pause
goto GIT_MENU

:GIT_SET_REMOTE
cls
echo ==============================================================================
echo  PRISM - Register / Change Git Remote Repository (origin)
echo ==============================================================================
echo.
if exist "%REPO_ROOT%\.git" goto GIT_SET_REMOTE_CONFIG
echo [INFO] No .git repository found in %REPO_ROOT%.
set "DO_INIT="
set /p DO_INIT="Initialize a new git repository here? (Y/N) [Y]: "
if "%DO_INIT%"=="" set "DO_INIT=Y"
if /i not "%DO_INIT%"=="Y" goto GIT_MENU
git init
git branch -M main
echo.
:GIT_SET_REMOTE_CONFIG
echo Current remotes:
git remote -v
echo.
set "REMOTE_NAME="
set /p REMOTE_NAME="Remote name [default: origin]: "
if "%REMOTE_NAME%"=="" set "REMOTE_NAME=origin"
set "REMOTE_URL="
set /p REMOTE_URL="Repository URL (e.g. https://github.com/user/repo.git) [Enter to cancel]: "
if "%REMOTE_URL%"=="" goto GIT_MENU
git remote get-url "%REMOTE_NAME%" >nul 2>nul
if errorlevel 1 (
    git remote add "%REMOTE_NAME%" "%REMOTE_URL%"
    echo [OK] Added remote '%REMOTE_NAME%' -^> %REMOTE_URL%
) else (
    git remote set-url "%REMOTE_NAME%" "%REMOTE_URL%"
    echo [OK] Updated remote '%REMOTE_NAME%' -^> %REMOTE_URL%
)
echo.
echo Updated remotes:
git remote -v
echo.
pause
goto GIT_MENU

:GIT_STASH
cls
echo ==============================================================================
echo  PRISM - Git Stash (Save / Restore Uncommitted Changes)
echo ==============================================================================
echo  [1] Stash current changes (git stash push -u)
echo  [2] Pop latest stash      (git stash pop)
echo  [3] List stashes          (git stash list)
echo  [0] Back to Git Menu
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU
set "ST_CH="
set /p ST_CH="Select option (0-3): "
if "%ST_CH%"=="1" goto GIT_STASH_PUSH
if "%ST_CH%"=="2" git stash pop
if "%ST_CH%"=="3" git stash list
if "%ST_CH%"=="0" goto GIT_MENU
echo.
pause
goto GIT_MENU

:GIT_STASH_PUSH
set "ST_MSG="
set /p ST_MSG="Stash note [optional]: "
if "%ST_MSG%"=="" (
    git stash push -u
) else (
    git stash push -u -m "%ST_MSG%"
)
echo.
pause
goto GIT_MENU

:GIT_SYNC_UPSTREAM
cls
echo ==============================================================================
echo  PRISM - Sync with Upstream (FortoGraphy/prism-download-manager)
echo ==============================================================================
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU

REM Check if a rebase is already in progress
if exist "%REPO_ROOT%\.git\rebase-merge" goto GIT_SYNC_REBASE_ACTIVE
if exist "%REPO_ROOT%\.git\rebase-apply" goto GIT_SYNC_REBASE_ACTIVE

REM 1. Prevent running if there are uncommitted changes
for /f "delims=" %%I in ('git status --porcelain') do (
    color 0e
    echo [WARN] Uncommitted changes detected. Commit or stash them first!
    echo.
    git status -s
    echo.
    pause
    goto GIT_MENU
)

REM 2. Ensure upstream remote exists
git remote get-url upstream >nul 2>nul
if errorlevel 1 (
    echo [INFO] Adding upstream remote ^(FortoGraphy/prism-download-manager^)...
    git remote add upstream https://github.com/FortoGraphy/prism-download-manager.git
    if errorlevel 1 (
        color 0c
        echo [ERROR] Failed to add upstream remote.
        pause
        goto GIT_MENU
    )
)

REM 3. Enable git rerere so resolved conflicts are remembered automatically
git config rerere.enabled true

REM 4. Fetch latest upstream commits and tags
echo [1/4] Fetching upstream commits ^& tags...
git fetch upstream --tags --prune
if errorlevel 1 (
    color 0c
    echo [ERROR] Failed to fetch from upstream. Check your internet connection.
    pause
    goto GIT_MENU
)

REM 5. First-time migration: preserve your commits on 'custom' branch before resetting 'main'
git show-ref --verify --quiet refs/heads/custom
if errorlevel 1 (
    echo [INFO] Branch 'custom' not found. Creating 'custom' from current 'main'...
    git branch custom main
    if errorlevel 1 (
        color 0c
        echo [ERROR] Failed to create 'custom' branch from 'main'.
        pause
        goto GIT_MENU
    )
)

REM 6. Sync local 'main' to match upstream/main cleanly
echo [2/4] Updating local 'main' to match upstream/main...
git checkout main
if errorlevel 1 (
    color 0c
    echo [ERROR] Could not checkout 'main'.
    pause
    goto GIT_MENU
)
git reset --hard upstream/main
if errorlevel 1 (
    color 0c
    echo [ERROR] Could not reset 'main' to upstream/main.
    pause
    goto GIT_MENU
)

REM 7. Replay 'custom' commits on top of the updated 'main'
echo [3/4] Rebasing 'custom' onto updated 'main'...
git checkout custom
if errorlevel 1 (
    color 0c
    echo [ERROR] Could not checkout 'custom'.
    pause
    goto GIT_MENU
)
git rebase main
if errorlevel 1 (
    color 0e
    echo.
    echo ==============================================================================
    echo  [CONFLICT] Rebase paused. Conflicted file^(s^):
    echo ==============================================================================
    git diff --name-only --diff-filter=U
    echo.
    echo  How to finish:
    echo   1. Open the conflicted file^(s^) above in your editor and resolve them.
    echo   2. Return to Git Menu and run [13] Continue / Abort Rebase ^(option 1^).
    echo      ^(Or choose option 2 in [13] to abort safely without losing anything.^)
    echo.
    pause
    goto GIT_MENU
)

echo.
echo [4/4] Rebase succeeded! Branch 'custom' is now on top of the latest Prism.
echo.

REM 8. Optional push to origin
set "PUSH_SYNC="
set /p PUSH_SYNC="Push updated 'main' and 'custom' to origin? (Y/N) [N]: "
if /i "%PUSH_SYNC%"=="Y" (
    echo Pushing 'main' to origin...
    git push origin main --force-with-lease
    echo Pushing 'custom' to origin...
    git push -u origin custom --force-with-lease
    echo.
    echo [SUCCESS] GitHub fork updated!
) else (
    echo [INFO] Skipped push. You can push later from the Git Menu.
)
echo.
pause
goto GIT_MENU

:GIT_SYNC_REBASE_ACTIVE
color 0e
echo [WARN] A rebase is already in progress!
echo Use option [13] Continue / Abort Rebase to finish or cancel it first.
echo.
pause
goto GIT_MENU

:GIT_REBASE_CTRL
cls
echo ==============================================================================
echo  PRISM - Continue / Abort Active Rebase
echo ==============================================================================
echo.
call :REQUIRE_GIT_REPO
if errorlevel 1 goto GIT_MENU

if not exist "%REPO_ROOT%\.git\rebase-merge" if not exist "%REPO_ROOT%\.git\rebase-apply" (
    echo [INFO] No rebase is currently in progress.
    echo.
    pause
    goto GIT_MENU
)

echo Conflicted / remaining files:
git status -s
echo.
echo  [1] Stage All ^& Continue Rebase  (git add -A + git rebase --continue)
echo  [2] Abort Rebase Safely          (git rebase --abort)
echo  [0] Back to Git Menu
echo.
set "RB_CH="
set /p RB_CH="Select option (0-2): "
if "%RB_CH%"=="1" goto GIT_REBASE_CONTINUE
if "%RB_CH%"=="2" goto GIT_REBASE_ABORT
if "%RB_CH%"=="0" goto GIT_MENU
goto GIT_REBASE_CTRL

:GIT_REBASE_CONTINUE
echo.
echo Staging resolved files and continuing rebase...
git add -A
git -c core.editor=true rebase --continue
if errorlevel 1 (
    color 0e
    echo.
    echo [WARN] Rebase stopped again ^(more conflicts or unresolved markers^).
    git diff --name-only --diff-filter=U
    echo.
    pause
    goto GIT_MENU
)
echo.
echo [SUCCESS] Rebase completed!
echo.
set "PUSH_RB="
set /p PUSH_RB="Push updated 'main' and 'custom' to origin now? (Y/N) [N]: "
if /i "%PUSH_RB%"=="Y" (
    git push origin main --force-with-lease
    git push -u origin custom --force-with-lease
)
echo.
pause
goto GIT_MENU

:GIT_REBASE_ABORT
echo.
git rebase --abort
echo [INFO] Rebase aborted cleanly. Your branch was restored.
echo.
pause
goto GIT_MENU

:REQUIRE_GIT_REPO
if exist "%REPO_ROOT%\.git" exit /b 0
color 0c
echo [ERROR] No .git repository found in %REPO_ROOT%!
echo Use option [10] Register / Change Remote Repo to initialize git first.
pause
exit /b 1

:: ============================================================================
:: Helper Subroutines
:: ============================================================================
:REQUIRE_CARGO
where cargo >nul 2>nul
if errorlevel 1 (
    color 0c
    echo [ERROR] Rust / Cargo is not installed or not in PATH!
    echo Install from: https://rustup.rs
    pause
    exit /b 1
)
exit /b 0

:REQUIRE_NODE
where node >nul 2>nul
if errorlevel 1 (
    color 0c
    echo [ERROR] Node.js / npm is not installed or not in PATH!
    echo Install Node.js 24 LTS from: https://nodejs.org
    pause
    exit /b 1
)
exit /b 0

:ENSURE_APP_MODULES
if exist "%REPO_ROOT%\app\node_modules" exit /b 0
echo [INFO] app\node_modules not found. Running npm ci --prefix app...
call npm ci --prefix "%REPO_ROOT%\app"
if errorlevel 1 (
    color 0c
    echo [ERROR] Failed to install app dependencies.
    pause
    exit /b 1
)
exit /b 0

:ENSURE_EXT_MODULES
if exist "%REPO_ROOT%\extension\node_modules" exit /b 0
echo [INFO] extension\node_modules not found. Running npm ci --prefix extension...
call npm ci --prefix "%REPO_ROOT%\extension"
if errorlevel 1 (
    color 0c
    echo [ERROR] Failed to install extension dependencies.
    pause
    exit /b 1
)
exit /b 0

:ENSURE_EXTENSION_BUILT
if exist "%REPO_ROOT%\extension\build\firefox" if exist "%REPO_ROOT%\extension\build\chromium" exit /b 0
echo [INFO] Extension build not found (required by Tauri bundle). Building extension...
call :ENSURE_EXT_MODULES
if errorlevel 1 exit /b 1
call npm run build --prefix "%REPO_ROOT%\extension"
if errorlevel 1 (
    color 0c
    echo [ERROR] Failed to build browser extension.
    pause
    exit /b 1
)
exit /b 0

:SHOW_RELEASE_ARTIFACTS
echo.
echo Generated files:
if exist "%REPO_ROOT%\target\release\bundle\nsis" dir /b "%REPO_ROOT%\target\release\bundle\nsis\*.exe" 2>nul
if exist "%REPO_ROOT%\target\release\bundle\msi" dir /b "%REPO_ROOT%\target\release\bundle\msi\*.msi" 2>nul
if exist "%REPO_ROOT%\packaging\out" dir /b "%REPO_ROOT%\packaging\out\*.zip" 2>nul
echo.
exit /b 0

:OP_FAIL
color 0c
echo.
echo [ERROR] Operation failed. Review the output above.
pause
goto MAIN_MENU

:EXIT_APP
endlocal
exit /b 0