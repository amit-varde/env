#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# File: env/scripts/export-ssh-config.sh
# Description: Encrypt the host files skel/ssh/config Includes, for publishing
# -----------------------------------------------------------------------------
# For each "Include config.d/<name>" line in skel/ssh/config, encrypts
# ~/.ssh/config.d/<name> into skel/ssh/config.d/<name>.gpg (ASCII-armored, AES256).
# Only listed files are published, and local.conf never is: it holds your user
# and key. A host of your own that only ~/.ssh/config Includes stays private.
#
# gpg prompts for the passphrase. Store that passphrase in 1Password, not in
# this repo. Non-interactive:
#   SSH_CONFIG_PASS_FILE=/path/to/mode-600-file ./scripts/export-ssh-config.sh
#
# Environment:
#   ENV_SSH_SSH_HOME   read host files from here instead of ~/.ssh
#
# Exit: 0 at least one file written, 1 nothing to encrypt or gpg failed. A
# failed run leaves the earlier .gpg files; re-running is safe.
# -----------------------------------------------------------------------------
set -eu
. "$(dirname "$0")/lib.sh"

SSH_HOME="${ENV_SSH_SSH_HOME:-$HOME/.ssh}"
if [ -n "${SSH_CONFIG_PASS_FILE:-}" ]; then
  [ -f "$SSH_CONFIG_PASS_FILE" ] || { echo "missing SSH_CONFIG_PASS_FILE"; exit 1; }
fi

names="$(awk 'tolower($1)=="include" { for (i = 2; i <= NF; i++) if ($i ~ /^config\.d\/[^*?\/]+$/) print substr($i, 10) }' "$ROOT/skel/ssh/config")"
written=0
for name in $names; do
  [ "$name" != local.conf ] || continue
  src="$SSH_HOME/config.d/$name"
  if [ ! -f "$src" ]; then
    echo "skip $name: no $src"
    continue
  fi
  out="$ROOT/skel/ssh/config.d/$name.gpg"
  if [ -n "${SSH_CONFIG_PASS_FILE:-}" ]; then
    gpg --batch --yes --pinentry-mode loopback --passphrase-file "$SSH_CONFIG_PASS_FILE" \
      --symmetric --cipher-algo AES256 --armor -o "$out" "$src"
  else
    gpg --symmetric --cipher-algo AES256 --armor --yes -o "$out" "$src"
  fi
  echo "wrote ${out#$ROOT/}"
  written=1
done
[ "$written" -eq 1 ] || { echo "nothing to encrypt: skel/ssh/config Includes no file present in $SSH_HOME/config.d"; exit 1; }
