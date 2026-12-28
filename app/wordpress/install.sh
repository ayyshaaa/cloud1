#!/bin/sh
# Installe WordPress une seule fois. Chaque étape vérifie d'abord si elle est déjà faite.
set -eu

cd /var/www/html

if ! wp core is-installed; then
    echo "Installation de WordPress"
    wp core install \
        --url="https://$DOMAIN_NAME" \
        --title="$WP_TITLE" \
        --admin_user="$WP_ADMIN_USER" \
        --admin_password="$WP_ADMIN_PASSWORD" \
        --admin_email="$WP_ADMIN_EMAIL" \
        --skip-email
else
    echo "WordPress est déjà installé"
fi

if ! wp user get "$WP_USER" --field=ID >/dev/null 2>&1; then
    wp user create "$WP_USER" "$WP_USER_EMAIL" \
        --user_pass="$WP_USER_PASSWORD" \
        --role=author
fi
