#!/bin/sh
# Crée ansible/group_vars/all/vault.yml : mots de passe tirés au hasard,
# puis fichier chiffré. Rien n'est écrit en clair sur le disque.
set -eu
cd "$(dirname "$0")/../ansible"

vault=group_vars/all/vault.yml
if [ -e "$vault" ]; then
    echo "$vault existe déjà. Pour le modifier : make vault-edit" >&2
    exit 1
fi

random() { python3 -c 'import secrets; print(secrets.token_urlsafe(24))'; }

trap 'stty echo 2>/dev/null || true' EXIT
printf "Token DuckDNS (rien ne s'affiche) : "
stty -echo 2>/dev/null || true
read -r token
stty echo 2>/dev/null || true
echo
printf "Ton email (compte admin WordPress et Let's Encrypt) : "
read -r admin_email
printf "Email du second compte WordPress (différent du premier) : "
read -r user_email
[ -n "$token" ] && [ -n "$admin_email" ] && [ -n "$user_email" ] && [ "$admin_email" != "$user_email" ] || {
    echo "Il faut un token et deux emails différents." >&2
    exit 1
}

echo "Choisis maintenant le mot de passe du vault, et garde-le dans ton gestionnaire."
umask 077
{
    echo "duckdns_token: \"$token\""
    echo "wp_admin_email: \"$admin_email\""
    echo "wp_user_email: \"$user_email\""
    echo "db_password: \"$(random)\""
    echo "db_root_password: \"$(random)\""
    echo "wp_admin_password: \"$(random)\""
    echo "wp_user_password: \"$(random)\""
} | ../.venv/bin/ansible-vault encrypt --output "$vault" -
echo "Créé : ansible/$vault. Il est chiffré, tu peux le commiter."
