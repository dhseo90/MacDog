#!/usr/bin/env bash

usage_provider_mode() {
  local value
  value="$(/usr/bin/defaults read "$BUNDLE_ID" usageProviderMode 2>/dev/null || true)"
  case "$value" in
    codex|grok|claude|antigravity) printf '%s' "$value" ;;
    *) printf 'codex' ;;
  esac
}

usage_enabled_provider_mask() {
  /usr/bin/defaults read "$BUNDLE_ID" usageEnabledProviderMask 2>/dev/null || true
}

codex_cache_enabled() {
  local mode="$1" mask="$2"
  if [[ "$mask" =~ ^[0-9]+$ ]]; then
    # UsageProviderMask.codex is bit 0. An empty visible selection defaults to Codex.
    (( (10#$mask & 1) != 0 || (10#$mask & 15) == 0 ))
  else
    [[ "$mode" == "codex" ]]
  fi
}
