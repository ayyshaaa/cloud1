#!/bin/sh
# Lance une commande avec les clés AWS. Si elles ne sont pas déjà dans
# l'environnement, les demande. Elles ne sont jamais écrites sur le disque.
set -eu
if [ -z "${AWS_ACCESS_KEY_ID:-}" ] || [ -z "${AWS_SECRET_ACCESS_KEY:-}" ]; then
    trap 'stty echo 2>/dev/null || true' EXIT INT TERM
    printf "AWS Access Key ID : " >&2
    read -r AWS_ACCESS_KEY_ID
    printf "AWS Secret Access Key (rien ne s'affiche) : " >&2
    stty -echo 2>/dev/null || true
    read -r AWS_SECRET_ACCESS_KEY
    stty echo 2>/dev/null || true
    echo >&2
    trap - EXIT INT TERM
    export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
fi
exec "$@"
