#!/usr/bin/env bash
# Regression tests for vps-site-setup.sh.
#
# 1. ask_var used `local name="$1" ... val="${!name:-}"`: bash expands every
#    RHS of a single `local` before assigning any, so the indirect expansion
#    had an empty target -> "name: invalid indirect expansion".
# 2. choose_site_type printed its menu to stdout, which polluted the value
#    captured by `type="$(choose_site_type)"`.
# 3. DB_ENGINE/DB_NAME/DB_USER/DB_PASS were only set by provision_db, so
#    save_site_meta hit "DB_ENGINE: unbound variable" when SITE_DB=none.
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# `help` dispatches to usage() so sourcing defines the functions without side effects.
source "$SCRIPT_DIR/vps-site-setup.sh" help >/dev/null 2>&1

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

NONINTERACTIVE=1

# --- 1. ask_var reads an env var by name -----------------------------------
export SITE_TEST_VAR=from-env
[[ "$(ask_var SITE_TEST_VAR 'prompt' 'fallback')" == "from-env" ]] \
  || fail "env var should win over default"

unset SITE_TEST_VAR
[[ "$(ask_var SITE_TEST_VAR 'prompt' 'fallback')" == "fallback" ]] \
  || fail "unset env var should fall back to default"

export SITE_TEST_VAR=
[[ "$(ask_var SITE_TEST_VAR 'prompt' 'fallback')" == "fallback" ]] \
  || fail "empty env var should fall back to default"

# --- 2. choose_site_type returns only the type on stdout -------------------
export SITE_TYPE=3
[[ "$(choose_site_type 2>/dev/null)" == "3" ]] \
  || fail "choose_site_type must print only the type to stdout"

# --- 3. DB_* defaults exist even without a provisioned database ------------
[[ "$DB_ENGINE" == "none" ]] || fail "DB_ENGINE should default to none"
[[ -n "${DB_NAME+x}" && -n "${DB_USER+x}" && -n "${DB_PASS+x}" ]] \
  || fail "DB_NAME/DB_USER/DB_PASS must be defined"

# --- 4. resolve_site_domain: argument wins, env var is the fallback -------
# Bug: `site-add` only read the domain from an env var, and `sudo` strips
# exported env vars by default -> "ERROR: Invalid hostname: " with no value.
[[ "$(resolve_site_domain example.com)" == "example.com" ]] \
  || fail "positional argument must be used as the domain"

export SITE_DOMAIN=env.example.com
[[ "$(resolve_site_domain)" == "env.example.com" ]] \
  || fail "SITE_DOMAIN must be used when no argument is given"

[[ "$(resolve_site_domain arg.example.com)" == "arg.example.com" ]] \
  || fail "argument must win over SITE_DOMAIN"

[[ "$(resolve_site_domain EXAMPLE.COM)" == "example.com" ]] \
  || fail "domain must be lowercased"

unset SITE_DOMAIN
[[ -z "$(resolve_site_domain)" ]] || fail "missing domain must resolve to empty"

# --- 5. site-add without a domain must not print the empty-hostname error ---
# The reported symptom was "ERROR: Invalid hostname: " — an empty value that
# named neither the missing input nor how to supply it.
out="$(bash -c '
  source "$1" help >/dev/null 2>&1
  need_root() { :; }
  NONINTERACTIVE=1
  main site-add
' _ "$SCRIPT_DIR/vps-site-setup.sh" 2>&1 || true)"

[[ "$out" != *"Invalid hostname: "* ]] \
  || fail "site-add must not report an empty hostname as invalid: $out"
[[ "$out" == *"No domain supplied"* ]] \
  || fail "site-add must explain that no domain was supplied: $out"

printf 'ok: vps-site-setup\n'
