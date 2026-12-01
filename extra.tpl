#!/usr/bin/env zsh
# extra.tpl — template for ~/.extra. Materialized via `op inject` by install.sh,
# or copied as-is if 1Password CLI is unavailable.
#
# To regenerate manually:    op inject -i extra.tpl -o ~/.extra && chmod 600 ~/.extra
# To inspect placeholders:   grep -oE 'op:/+[^ )}]*' extra.tpl

# =============================================================================
# GetYourGuide
# =============================================================================
# Create a 1Password item "GYG" (Private vault) with fields:
#   - databricks_host       (Text)
#   - aws_profile           (Text)   e.g. production/developer
#   - aws_codeartifact_domain (Text) e.g. getyourguide
#   - aws_account_id        (Text)   e.g. 130607246975
# Then `op signin` once per laptop and re-run `./install.sh link`.

export MLFLOW_TRACKING_URI=databricks
export DATABRICKS_HOST="op://Private/GYG/databricks_host"

# AWS CodeArtifact token. Rule: shell start never fetches, it only reads the
# cache. AWS credentials here come from a sign-in helper; when its session has
# expired, any `aws` call opens a browser sign-in and waits up to a minute,
# which would hang every new shell. `ca-refresh` is the only command that
# fetches; a preexec hook carries a refresh from one terminal to every other
# open shell.
# Cache folder must be ours: macOS TMPDIR is per-user, else ~/.cache, because
# another local user could plant these names in a shared /tmp.
_CA_CACHE_DIR="${TMPDIR:-/tmp}"
[[ -O $_CA_CACHE_DIR ]] || _CA_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}"
_CA_CACHE_FILE="${_CA_CACHE_DIR%/}/codeartifact-token-${USER}"
_CA_CACHE_TTL=36000   # 10h
_CA_AWS_PROFILE="op://Private/GYG/aws_profile"
_CA_AWS_DOMAIN="op://Private/GYG/aws_codeartifact_domain"
_CA_AWS_ACCOUNT="op://Private/GYG/aws_account_id"
_CA_HINT_FILE="${_CA_CACHE_FILE}.hint"
_CA_HINT_INTERVAL=3600   # at most one "expired" hint per hour, across shells
typeset -g _ca_loaded_mtime=0   # cache mtime this shell last loaded

# Builtins only: no fork at shell start or at each prompt.
zmodload zsh/datetime
zmodload -F zsh/stat b:zstat

# Set the caller's (local) REPLY to the mtime of $1; 1 if missing.
_ca_mtime() {
  local -a st
  zstat -A st +mtime "$1" 2>/dev/null || return 1
  REPLY=${st[@]}
}

_ca_export() {
  export POETRY_HTTP_BASIC_CODEARTIFACT_USERNAME=aws
  export POETRY_HTTP_BASIC_CODEARTIFACT_PASSWORD="$1"
  export CODEARTIFACT_AUTH_TOKEN="$1"
}

# Export the cached token when fresh and valid; 1 otherwise. Only a regular
# file we own: a FIFO planted there must not block shell start.
_ca_load() {
  setopt localoptions noxtrace   # keep the token out of `zsh -x` traces
  local REPLY token
  [[ -f $_CA_CACHE_FILE && -O $_CA_CACHE_FILE && -r $_CA_CACHE_FILE ]] || return 1
  _ca_mtime "$_CA_CACHE_FILE" || return 1
  _ca_loaded_mtime=$REPLY
  (( EPOCHSECONDS - REPLY >= 0 && EPOCHSECONDS - REPLY < _CA_CACHE_TTL )) || return 1
  token="$(<$_CA_CACHE_FILE)"
  _ca_valid "$token" || return 1
  _ca_export "$token"
}

_ca_hint() {
  [[ -o interactive && -t 1 ]] || return 0
  local REPLY
  _ca_mtime "$_CA_HINT_FILE" && (( EPOCHSECONDS - REPLY < _CA_HINT_INTERVAL )) && return 0
  { : >| "$_CA_HINT_FILE" } 2>/dev/null
  printf '\033[33m⚠\033[0m CodeArtifact token missing or expired; run \033[1mca-refresh\033[0m\n'
}

_ca_valid() { [[ -n $1 && $1 != None && $1 != *[[:space:]]* ]] }

# Atomic write: private temp file in the same folder, then rename over the cache.
_ca_store() {
  local tmp="${_CA_CACHE_FILE}.tmp.$$"
  command rm -f -- "$tmp" || return 1
  ( umask 077 && setopt noclobber && command mkdir -p -- "${_CA_CACHE_FILE:h}" \
    && print -rn -- "$1" > "$tmp" ) || { command rm -f -- "$tmp"; return 1; }
  command mv -f -- "$tmp" "$_CA_CACHE_FILE"
}

ca-refresh() {
  setopt localoptions noxtrace   # keep the token out of `zsh -x` traces
  whence aws >/dev/null || { print -u2 "ca-refresh: aws CLI not found in PATH."; return 1; }
  local token
  token=$(aws codeartifact get-authorization-token --profile "$_CA_AWS_PROFILE" \
    --domain "$_CA_AWS_DOMAIN" --domain-owner "$_CA_AWS_ACCOUNT" \
    --query authorizationToken --output text)
  if (( $? != 0 )) || ! _ca_valid "$token"; then
    print -u2 "Could not fetch CodeArtifact token. If a browser sign-in opened, finish it within 60 s, then run ca-refresh again."
    return 1
  fi
  _ca_store "$token" || { print -u2 "ca-refresh: could not write $_CA_CACHE_FILE"; return 1; }
  _ca_load || { print -u2 "ca-refresh: could not read back $_CA_CACHE_FILE"; return 1; }
  print "CodeArtifact token refreshed (good for $(( _CA_CACHE_TTL / 3600 )) h)."
}

# Re-load when another shell rewrote the cache. Runs before each command, not
# at the prompt: the next command typed in an idle shell must already see the
# new token. Must never fail or fork.
_ca_preexec() {
  local REPLY
  _ca_mtime "$_CA_CACHE_FILE" && (( REPLY != _ca_loaded_mtime )) && _ca_load
  return 0
}

_ca_load || _ca_hint
autoload -Uz add-zsh-hook
add-zsh-hook preexec _ca_preexec

# =============================================================================
# Personal secrets (optional — add your own, modeled on the GYG block above)
# =============================================================================
# Reference format (see https://developer.1password.com/docs/cli/secret-references):
#     <vault>/<item>/<field>      e.g. Private/OpenAI/credential
# Lines below are placeholders (not real op references, so op inject ignores
# them); replace the placeholder with a real reference and uncomment.
# export OPENAI_API_KEY="<vault/item/field>"
# export ANTHROPIC_API_KEY="<vault/item/field>"
# export GITHUB_TOKEN="<vault/item/field>"

# =============================================================================
# Cursor MCP server credentials  (consumed by ~/.cursor/mcp.json via ${env:...})
# =============================================================================
# Create a 1Password item "CursorMCP" (Private vault) with two password fields:
#   - github_token   GitHub token used as the Bearer for the "github" MCP server
#   - coolify_token  Coolify access token for the "coolify" MCP server
# Then: op signin && op inject -i extra.tpl -o ~/.extra && chmod 600 ~/.extra
export GITHUB_MCP_TOKEN="op://Private/CursorMCP/github_token"
export COOLIFY_ACCESS_TOKEN="op://Private/CursorMCP/coolify_token"
