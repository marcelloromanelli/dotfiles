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
#   - aws_profile           (Text)   e.g. <env>/<role>
#   - aws_codeartifact_domain (Text) e.g. <domain>
#   - aws_account_id        (Text)   e.g. 123456789012
# Then `op signin` once per laptop and re-run `./install.sh link`.

export MLFLOW_TRACKING_URI=databricks
export DATABRICKS_HOST="op://Private/GYG/databricks_host"

# AWS CodeArtifact settings. Values only: the code is in codeartifact.zsh (tracked),
# which .zshrc loads right after this file.
_CA_AWS_PROFILE="op://Private/GYG/aws_profile"
_CA_AWS_DOMAIN="op://Private/GYG/aws_codeartifact_domain"
_CA_AWS_ACCOUNT="op://Private/GYG/aws_account_id"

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
