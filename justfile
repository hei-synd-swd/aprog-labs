##################################################
# Variables
#
open := if os() == "linux" {
  "xdg-open"
} else if os() == "macos" {
  "open"
} else {
  "start \"\" /max"
}

project_dir   := justfile_directory()
project_name  := file_stem(justfile_directory())

rust_version  := "rustc --version"
rustup_url    := "https://sh.rustup.rs"

gh_version    := "gh --version | head -n1"

lq_version    := "lq --version"
lq_github     := "https://github.com/tschinz/langquest"

exercises_dir := "exercises"
labs_dir      := "labs"

set shell := ["bash", "-uc"]
set windows-shell := ["powershell.exe", "-NoLogo", "-NoProfile", "-Command"]

##################################################
# COMMANDS
#
# List all commands
@default:
  just --list

# Information about the environment
@info:
  echo "Environment Informations\n------------------------\n"
  echo "    OS          : {{os()}}({{arch()}})"
  echo "    Open        : {{open}}"
  echo "    Rust        : `{{rust_version}}`"
  echo "    GitHub CLI  : `{{gh_version}}`"
  echo "    LangQuest   : `{{lq_version}}`"
  echo "    Projectdir  : {{project_dir}}"
  echo "    Projectname : {{project_name}}"
  echo "    Exercises   : {{exercises_dir}}"
  echo "    Labs        : {{labs_dir}}"

# install required sw (Rust toolchain + GitHub CLI + LangQuest)
[linux]
[macos]
@install:
  echo "Install Rust (rustup)"
  command -v cargo >/dev/null 2>&1 || curl --proto '=https' --tlsv1.2 -sSf {{rustup_url}} | sh -s -- -y
  echo "Install GitHub CLI (gh)"
  command -v gh >/dev/null 2>&1 || { if command -v brew >/dev/null 2>&1; then brew install gh; elif command -v apt-get >/dev/null 2>&1; then sudo apt-get update && sudo apt-get install -y gh; elif command -v dnf >/dev/null 2>&1; then sudo dnf install -y gh; elif command -v pacman >/dev/null 2>&1; then sudo pacman -S --noconfirm github-cli; else echo "Please install gh manually: https://github.com/cli/cli#installation"; fi; }
  echo "Authenticate GitHub CLI (gh) - required by LangQuest"
  gh auth status >/dev/null 2>&1 || gh auth login
  echo "Install LangQuest"
  . "$HOME/.cargo/env" && cargo install --git {{lq_github}}

# install required sw (Rust toolchain + GitHub CLI + LangQuest)
[windows]
[script('powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File')]
[extension('.ps1')]
install:
  Write-Host "Install Rust (rustup)"
  if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) { winget install --id Rustlang.Rustup -e --accept-source-agreements --accept-package-agreements }
  Write-Host "Install GitHub CLI (gh)"
  if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { winget install --id GitHub.cli -e --accept-source-agreements --accept-package-agreements }
  # winget installs don't reach this session's PATH, reload it from the registry
  $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
  Write-Host "Authenticate GitHub CLI (gh) - required by LangQuest"
  gh auth status *> $null
  if ($LASTEXITCODE -ne 0) { gh auth login }
  Write-Host "Install LangQuest"
  & "$env:USERPROFILE\.cargo\bin\cargo" install --git {{lq_github}}

# open the exercises in their own Zed window, then start LangQuest
@ex-start dir=exercises_dir: (_zed-open dir)
  lq --repo {{dir}}

# open one lab in its own Zed window (e.g. just lab-start 04-minibus)
lab-start name: (_zed-open name)

# print current exercise and overall progress
@ex-status dir=exercises_dir:
  lq --repo {{dir}} status

# wipe all progress and start fresh
@ex-reset dir=exercises_dir:
  lq --repo {{dir}} --reset

# set up rust-analyzer (Zed): write every project into the linkedProjects of .zed/settings.json
#  - every valid Cargo.toml without a Cargo.toml in its parent dir (skips workspace
#    members, solution/ copies and deliberately broken manifests)
#  - every single-file exercise .rs (not in solution/ or src/, no linked Cargo.toml
#    next to it); rust-analyzer loads these as standalone files with the std sysroot
[unix]
@ide-setup:
  sysroot="$(rustc --print sysroot)/lib/rustlib/src/rust/library"; \
  [ -d "$sysroot" ] || rustup component add rust-src; \
  find {{exercises_dir}} {{labs_dir}} -name Cargo.toml -not -path '*/target/*' \
    | while IFS= read -r toml; do \
        [ -f "$(dirname "$(dirname "$toml")")/Cargo.toml" ] && continue; \
        cargo metadata --no-deps --offline --format-version 1 --manifest-path "$toml" >/dev/null 2>&1 \
          && printf '%s\n' "$toml"; \
      done > .zed/tomls.tmp; \
  { cat .zed/tomls.tmp; \
    find {{exercises_dir}} -name '*.rs' -not -path '*/solution/*' -not -path '*/src/*' -not -path '*/target/*' \
    | while IFS= read -r rs; do \
        grep -qxF "$(dirname "$rs")/Cargo.toml" .zed/tomls.tmp || printf '%s\n' "$rs"; \
      done; } | LC_ALL=C sort | sed 's/.*/          "&",/' > .zed/linked.tmp; \
  awk 'FNR==NR { l = l $0 "\n"; next } \
       /"linkedProjects": \[/ { print; printf "%s", l; skip = 1; next } \
       skip && /^ *\],/ { skip = 0 } \
       !skip' .zed/linked.tmp .zed/settings.json > .zed/settings.tmp \
    && mv .zed/settings.tmp .zed/settings.json; \
  rm -f .zed/tomls.tmp .zed/linked.tmp; \
  echo ".zed/settings.json linkedProjects written"

# set up rust-analyzer (Zed): same rules as the unix recipe above
[windows]
[script('powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File')]
[extension('.ps1')]
ide-setup:
  $sysroot = (rustc --print sysroot).Trim() + "/lib/rustlib/src/rust/library"
  if (-not (Test-Path $sysroot)) { rustup component add rust-src }
  $root = "{{project_dir}}"
  $tomls = @(Get-ChildItem "$root/{{exercises_dir}}", "$root/{{labs_dir}}" -Recurse -Filter Cargo.toml |
    Where-Object { $_.FullName -notmatch '[\\/]target[\\/]' } |
    Where-Object { -not (Test-Path (Join-Path $_.Directory.Parent.FullName 'Cargo.toml')) } |
    Where-Object { cargo metadata --no-deps --offline --format-version 1 --manifest-path $_.FullName *> $null; $LASTEXITCODE -eq 0 } |
    ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/') })
  $files = @(Get-ChildItem "$root/{{exercises_dir}}" -Recurse -Filter *.rs |
    Where-Object { $_.FullName -notmatch '[\\/](solution|src|target)[\\/]' } |
    ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/') } |
    Where-Object { $tomls -notcontains ($_.Substring(0, $_.LastIndexOf('/')) + '/Cargo.toml') })
  [string[]]$linked = $tomls + $files
  # ordinal sort = unix `LC_ALL=C sort`, so the generated file is identical on every OS
  [Array]::Sort($linked, [StringComparer]::Ordinal)
  $entries = ($linked | ForEach-Object { "          `"$_`"," }) -join "`n"
  $settings = (Get-Content "$root/.zed/settings.json" -Raw) -replace '(?s)("linkedProjects": \[\r?\n).*?(\r?\n *\],)', "`${1}$entries`${2}"
  [IO.File]::WriteAllText("$root/.zed/settings.json", $settings)
  Write-Host ".zed/settings.json linkedProjects written"

# open a folder (path, or lab name under labs/*/) as its own Zed project: Zed only reads
# .zed/ and AGENTS.md from the opened root, so copy them in (gitignored), keeping only
# the linkedProjects inside that folder. Fewer projects = faster rust-analyzer start.
[unix]
_zed-open target:
  #!/usr/bin/env bash
  set -euo pipefail
  d="{{target}}"; d="${d%/}"
  if [ ! -d "$d" ]; then
    m=$(find {{labs_dir}} -mindepth 2 -maxdepth 2 -type d -name "$d")
    [ -n "$m" ] && [ "$(printf '%s\n' "$m" | wc -l)" -eq 1 ] || { echo "no unique lab '$d' in {{labs_dir}}/*/"; exit 1; }
    d="$m"
  fi
  mkdir -p "$d/.zed"
  awk -v p="\"$d/" '
    /"linkedProjects": \[/ { print; inl = 1; next }
    inl && /^ *\],/ { inl = 0 }
    inl { i = index($0, p); if (!i) next; $0 = substr($0, 1, i) substr($0, i + length(p)) }
    { print }' .zed/settings.json > "$d/.zed/settings.json"
  cp AGENTS.md "$d/AGENTS.md"
  if command -v zed >/dev/null 2>&1; then zed "$d"; else echo "zed CLI not found, open $d in Zed"; fi

# open a folder as its own Zed project: same rules as the unix recipe above
[windows]
[script('powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File')]
[extension('.ps1')]
_zed-open target:
  $root = "{{project_dir}}"
  $d = "{{target}}".Replace('\', '/').TrimEnd('/')
  if (-not (Test-Path "$root/$d" -PathType Container)) {
    $m = @(Get-ChildItem "$root/{{labs_dir}}" -Directory | Get-ChildItem -Directory -Filter $d)
    if ($m.Count -ne 1) { Write-Host "no unique lab '$d' in {{labs_dir}}/*/"; exit 1 }
    $d = $m[0].FullName.Substring($root.Length + 1).Replace('\', '/')
  }
  New-Item -ItemType Directory -Force "$root/$d/.zed" | Out-Null
  $p = "`"$d/"
  $inl = $false
  $lines = foreach ($line in Get-Content "$root/.zed/settings.json") {
    if ($line -match '"linkedProjects": \[') { $inl = $true; $line; continue }
    if ($inl -and $line -match '^ *\],') { $inl = $false }
    if ($inl) { if ($line.Contains($p)) { $line.Replace($p, '"') }; continue }
    $line
  }
  [IO.File]::WriteAllText("$root/$d/.zed/settings.json", ($lines -join "`n") + "`n")
  Copy-Item "$root/AGENTS.md" "$root/$d/AGENTS.md"
  if (Get-Command zed -ErrorAction SilentlyContinue) { zed "$root/$d" } else { Write-Host "zed CLI not found, open $d in Zed" }

# remove build artifacts and generated files (keeps LangQuest progress)
[unix]
@clean:
  find . -type d -name target -not -path './.git/*' -prune -exec rm -rf {} +
  find . \( -name .DS_Store -o -name '*.rs.bk' -o -name '*.pdb' -o -name '.rust-project.json' -o -name rust-project.json \) -not -path './.git/*' -delete
  find {{exercises_dir}} -name Cargo.lock -delete
  # lq's rustc output and temp dirs left behind by interrupted compiles
  find {{exercises_dir}} \( -name '.lq_*' -o -type d \( -name 'rmeta??????' -o -name 'rustc??????' \) \) -prune -exec rm -rf {} +
  echo "cleaned"

# remove build artifacts and generated files (keeps LangQuest progress)
[windows]
[script('powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File')]
[extension('.ps1')]
clean:
  Set-Location "{{project_dir}}"
  Get-ChildItem -Recurse -Force -Directory -Filter target |
    Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' } |
    Remove-Item -Recurse -Force
  Get-ChildItem -Recurse -Force -File |
    Where-Object {
      $_.FullName -notmatch '[\\/]\.git[\\/]' -and
      ($_.Name -in '.DS_Store', '.rust-project.json', 'rust-project.json' -or $_.Name -like '*.rs.bk' -or $_.Name -like '*.pdb')
    } |
    Remove-Item -Force
  Get-ChildItem {{exercises_dir}} -Recurse -Filter Cargo.lock | Remove-Item -Force
  # lq's rustc output and temp dirs left behind by interrupted compiles
  @(Get-ChildItem {{exercises_dir}} -Recurse -Force) |
    Where-Object { $_.Name -like '.lq_*' -or ($_.PSIsContainer -and $_.Name -match '^(rmeta|rustc)[A-Za-z0-9]{6}$') } |
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
  Write-Host "cleaned"
