#!/usr/bin/env bash
# install.sh — symlink the files in this repo into $HOME.
# Idempotent. Re-run any time to sync new files or refresh broken links.
#
# Usage:
#   ./install.sh                # link everything (default)
#   ./install.sh brew           # install Homebrew + run brew bundle (+ .local + .work)
#   ./install.sh macos          # apply macos-defaults.sh (asks first)
#   ./install.sh launchd        # install the daily autopull LaunchAgent
#   ./install.sh update         # git pull + re-link
#   ./install.sh doctor         # verify everything is wired up
#   ./install.sh unlink         # remove all symlinks
#   ./install.sh all            # brew + link + launchd + doctor

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"

# Each line:  <path-in-repo>  <path-relative-to-HOME>
LINKS=(
  ".zshrc                .zshrc"
  ".gitconfig            .gitconfig"
  ".gitignore            .gitignore"
  ".gitattributes        .gitattributes"
  ".editorconfig         .editorconfig"
  "starship.toml         .config/starship.toml"
  "ghostty.config        .config/ghostty/config"
  "claude/statusline.sh  .claude/statusline.sh"
)

if [[ -t 1 ]]; then
  B=$'\033[1m'; G=$'\033[32m'; Y=$'\033[33m'; R=$'\033[31m'; D=$'\033[2m'; N=$'\033[0m'
else B=''; G=''; Y=''; R=''; D=''; N=''; fi
info() { printf '%s==>%s %s\n'  "$B"   "$N" "$*"; }
ok()   { printf '%s ✓%s %s\n'   "$G"   "$N" "$*"; }
warn() { printf '%s ⚠%s %s\n'   "$Y"   "$N" "$*"; }
err()  { printf '%s ✗%s %s\n'   "$R"   "$N" "$*" >&2; }
skip() { printf '%s  -%s %s\n'  "$D"   "$N" "$*"; }

link_one() {
  local src="$REPO/$1" dst="$HOME/$2"
  [[ -e "$src" ]] || { err "missing in repo: $1"; return 1; }
  mkdir -p "$(dirname "$dst")"
  if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
    skip "~/$2 (already linked)"; return 0
  fi
  if [[ -e "$dst" || -L "$dst" ]]; then
    mkdir -p "$BACKUP/$(dirname "$2")"
    mv "$dst" "$BACKUP/$2"
    warn "backed up existing ~/$2 → ${BACKUP/$HOME/~}/$2"
  fi
  ln -s "$src" "$dst"
  ok "linked ~/$2"
}

unlink_one() {
  local src="$REPO/$1" dst="$HOME/$2"
  if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
    rm "$dst"; ok "unlinked ~/$2"
  else
    skip "~/$2 (not our symlink)"
  fi
}

cmd_link() {
  info "Linking $REPO → \$HOME"
  for entry in "${LINKS[@]}"; do
    link_one $entry
  done
  # Seed the gitconfig.local from example once (never overwrite).
  if [[ ! -e "$HOME/.gitconfig.local" ]]; then
    cp "$REPO/gitconfig.local.example" "$HOME/.gitconfig.local"
    chmod 600 "$HOME/.gitconfig.local"
    ok "seeded ~/.gitconfig.local (edit me)"
  else
    skip "~/.gitconfig.local already exists"
  fi

  # Seed ~/.extra from extra.tpl. If 1Password CLI is signed in, run
  # `op inject` to materialize op:// references; otherwise copy literally
  # (placeholders will be visible — user runs op inject after `op signin`).
  if [[ ! -e "$HOME/.extra" ]]; then
    if command -v op >/dev/null && op whoami >/dev/null 2>&1; then
      op inject -i "$REPO/extra.tpl" -o "$HOME/.extra"
      chmod 600 "$HOME/.extra"
      ok "materialized ~/.extra from extra.tpl via op inject"
    else
      cp "$REPO/extra.tpl" "$HOME/.extra"
      chmod 600 "$HOME/.extra"
      warn "seeded ~/.extra (placeholders unresolved — run 'op inject -i $REPO/extra.tpl -o ~/.extra' after 'op signin')"
    fi
  else
    skip "~/.extra already exists"
  fi

  # Activate the repo's git hooks (scoped to this repo only).
  if [[ -d "$REPO/.githooks" ]]; then
    chmod +x "$REPO"/.githooks/* 2>/dev/null || true
    git -C "$REPO" config core.hooksPath .githooks
    ok "enabled pre-commit hooks (.githooks/)"
  fi

  # Link .agents/skills/* into both ~/.cursor/skills and ~/.claude/skills so
  # Cursor and Claude Code auto-discover them. Idempotent.
  if [[ -d "$REPO/.agents/skills" ]]; then
    for tool_dir in "$HOME/.cursor/skills" "$HOME/.claude/skills"; do
      mkdir -p "$tool_dir"
      for skill_dir in "$REPO"/.agents/skills/*/; do
        [[ -d "$skill_dir" ]] || continue
        local name; name=$(basename "$skill_dir")
        local link="$tool_dir/$name"
        if [[ -L "$link" && "$(readlink "$link")" == "${skill_dir%/}" ]]; then
          skip "$link (already linked)"
        elif [[ -e "$link" ]]; then
          warn "$link exists and is not our symlink — leaving alone"
        else
          ln -s "${skill_dir%/}" "$link"
          ok "linked $link"
        fi
      done
    done
  fi
  # Point Claude Code's status line at the linked script. settings.json holds
  # per-machine secrets (MCP tokens), so merge the one key instead of tracking it.
  local cc="$HOME/.claude/settings.json"
  if command -v jq >/dev/null; then
    [[ -e "$cc" ]] || echo '{}' > "$cc"
    if [[ "$(jq -r '.statusLine.command // empty' "$cc")" == "~/.claude/statusline.sh" ]]; then
      skip "~/.claude/settings.json statusLine (already set)"
    else
      jq '.statusLine = {"type":"command","command":"~/.claude/statusline.sh","refreshInterval":30}' \
        "$cc" > "$cc.tmp" && mv "$cc.tmp" "$cc"
      ok "set statusLine in ~/.claude/settings.json"
    fi
  else
    warn "jq missing — statusLine not set in ~/.claude/settings.json"
  fi

  # Clean up empty backup dir.
  rmdir "$BACKUP" 2>/dev/null && rmdir "$(dirname "$BACKUP")" 2>/dev/null || true
  if [[ -d "$BACKUP" ]]; then info "Backups: $BACKUP"; fi
}

cmd_unlink() {
  info "Removing symlinks"
  for entry in "${LINKS[@]}"; do
    unlink_one $entry
  done
}

cmd_brew() {
  if ! command -v brew >/dev/null; then
    info "Installing Homebrew"
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  else
    skip "Homebrew already installed"
  fi
  [[ -x /opt/homebrew/bin/brew ]] && eval "$(/opt/homebrew/bin/brew shellenv)"
  info "Running brew bundle (Brewfile)"
  brew bundle --file="$REPO/Brewfile"
  for extra in Brewfile.work Brewfile.local; do
    if [[ -f "$REPO/$extra" ]]; then
      info "Running brew bundle ($extra)"
      brew bundle --file="$REPO/$extra"
    fi
  done
  info "Installing Codex with npm in ~/.local"
  env -u _VOLTA_TOOL_RECURSION npm install -g --prefix "$HOME/.local" @openai/codex
}

cmd_launchd() {
  local plist_src="$REPO/launchd/com.marcello.dotfiles-autopull.plist"
  local plist_dst="$HOME/Library/LaunchAgents/com.marcello.dotfiles-autopull.plist"
  [[ -f "$plist_src" ]] || { err "missing $plist_src"; return 1; }
  mkdir -p "$(dirname "$plist_dst")"
  # Substitute placeholders and write to LaunchAgents dir.
  sed -e "s|__DOTFILES__|$REPO|g" -e "s|__HOME__|$HOME|g" "$plist_src" > "$plist_dst"
  # Re-load: bootout if already loaded, then bootstrap.
  launchctl bootout "gui/$UID" "$plist_dst" 2>/dev/null || true
  if launchctl bootstrap "gui/$UID" "$plist_dst" 2>/dev/null; then
    ok "LaunchAgent installed: dotfiles-autopull (runs daily at 12:00 + at login)"
    info "Log: ~/Library/Logs/dotfiles-autopull.log"
  else
    err "launchctl bootstrap failed"; return 1
  fi
}

cmd_macos() {
  local script="$REPO/macos/defaults.sh"
  [[ -x "$script" ]] || { err "$script not found/executable"; return 1; }
  warn "About to apply macOS defaults (some require logout/restart)."
  read -r -p "Continue? [y/N] " r; [[ "$r" =~ ^[Yy]$ ]] || return 0
  "$script"
}

# Compare ~/.extra with extra.tpl. Prints variable names only, never values.
check_extra() {
  local extra="$HOME/.extra" name bad=0
  local re='^(export )?[A-Za-z_][A-Za-z0-9_]*='
  local fix="see 'op inject' at the top of extra.tpl (it replaces the whole file: back it up first)"
  [[ -r "$extra" ]] || { warn "~/.extra missing"; return 1; }
  while IFS= read -r name; do
    if ! grep -qE "^(export )?${name}=" "$extra"; then
      warn "~/.extra: $name is in extra.tpl but not set here"; bad=1
    elif grep -qE "^(export )?${name}=[\"']?op://" "$extra"; then
      warn "~/.extra: $name is an unresolved op:// reference"; bad=1
    fi
  done < <(grep -oE "$re" "$REPO/extra.tpl" | sed -E 's/^export //; s/=$//')
  if grep -q 'get-authorization-token' "$extra"; then
    warn "~/.extra: has an old copy of the CodeArtifact code (now in codeartifact.zsh); remove it"; bad=1
  fi
  if (( bad )); then info "To fix: $fix"; return 1; fi
  ok "~/.extra matches extra.tpl"
}

cmd_doctor() {
  info "Checking installation"
  local fail=0
  for entry in "${LINKS[@]}"; do
    set -- $entry
    local src="$REPO/$1" dst="$HOME/$2"
    if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
      ok "~/$2"
    else
      err "~/$2 not linked"; fail=1
    fi
  done
  for c in brew zsh git starship eza bat rg fd gh delta; do
    command -v "$c" >/dev/null && ok "$c" || warn "$c missing"
  done
  local extra_ok=1
  check_extra || extra_ok=0
  (( fail == 0 )) || { err "doctor found issues"; return 1; }
  if (( extra_ok )); then ok "all good"; else warn "links are fine, but ~/.extra needs attention"; fi
}

cmd_update() {
  info "git pull && relink"
  git -C "$REPO" pull --ff-only || { err "git pull failed"; return 1; }
  cmd_link
}

cmd_all() { cmd_brew; cmd_link; cmd_launchd; cmd_doctor || true; }

case "${1:-link}" in
  link|install) cmd_link ;;
  brew)         cmd_brew ;;
  macos)        cmd_macos ;;
  launchd)      cmd_launchd ;;
  update)       cmd_update ;;
  unlink)       cmd_unlink ;;
  doctor)       cmd_doctor ;;
  all)          cmd_all ;;
  -h|--help|help)
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) err "unknown: $1"; exit 1 ;;
esac
