#!/bin/sh
# Lance la stack en local avec des mots de passe jetables et un certificat
# auto-signé, puis vérifie les exigences du sujet. Supprime tout à la fin.
# Prérequis : Docker et openssl, ports 80 et 443 libres.
set -eu

src=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
export COMPOSE_PROJECT_NAME=cloud1test
D=cloud1.test
fails=0

cleanup() {
    cd "$work" && docker compose down -v --remove-orphans >/dev/null 2>&1
    rm -rf "$work"
}
trap cleanup EXIT

check() { # check "description" commande...
    desc=$1; shift
    if "$@" >/dev/null 2>&1; then echo "OK    $desc"
    else echo "ECHEC $desc"; fails=$((fails + 1)); fi
}
pw() { openssl rand -hex 12; }
get() { curl -ksS --noproxy '*' --resolve "$D:443:127.0.0.1" --resolve "$D:80:127.0.0.1" "$@"; }
code() { [ "$(get -o /dev/null -w '%{http_code}' "$2")" = "$1" ]; }
contains() { get -L "$1" | grep -q "$2"; }
not_published() { ! docker compose ps --format '{{.Ports}}' "$1" | grep -q -- '->'; }
wait_ready() {
    i=0
    until code 200 "https://$D/"; do
        i=$((i + 1)); [ $i -lt 90 ] || { docker compose ps -a; docker compose logs --tail 30; exit 1; }
        sleep 2
    done
}
wpcli() { docker compose run --rm -T --entrypoint wp wordpress-install "$@" 2>/dev/null; }

cp -r "$src/docker-compose.yml" "$src/nginx" "$src/wordpress" "$work"
cd "$work"
mkdir certs acme
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=$D" \
    -keyout certs/privkey.pem -out certs/fullchain.pem 2>/dev/null
cat > .env <<END
DOMAIN_NAME=$D
DB_NAME=wordpress
DB_USER=wp
DB_PASSWORD=$(pw)
DB_ROOT_PASSWORD=$(pw)
WP_TITLE=Cloud-1
WP_ADMIN_USER=patronne
WP_ADMIN_PASSWORD=$(pw)
WP_ADMIN_EMAIL=admin@example.com
WP_USER=autrice
WP_USER_PASSWORD=$(pw)
WP_USER_EMAIL=autrice@example.com
END

docker compose up -d --quiet-pull --wait
docker compose run --rm -T wordpress-install 2>/dev/null
wait_ready

check "WordPress répond en HTTPS"              code 200 "https://$D/"
check "HTTP redirige vers HTTPS"               code 301 "http://$D/"
check "réinstaller ne change rien"             sh -c "docker compose run --rm -T wordpress-install 2>/dev/null | grep -q 'déjà installé'"
check "la page de connexion s'affiche"         contains "https://$D/wp-login.php" user_login
check "/phpmyadmin mène à phpMyAdmin"          contains "https://$D/phpmyadmin" pma_username
check "nginx sert le style de phpMyAdmin"      code 200 "https://$D/phpmyadmin/themes/pmahomme/css/theme.css"
check "le code interne de phpMyAdmin est caché" code 404 "https://$D/phpmyadmin/vendor/autoload.php"
check "MariaDB n'est pas exposée"              not_published mariadb
check "phpMyAdmin n'est pas exposé en direct"  not_published phpmyadmin
check "PHP-FPM n'est pas exposé"               not_published wordpress
check "deux comptes WordPress existent"        [ "$(wpcli user list --format=count)" = 2 ]

pma_login() {
    jar=$work/jar; rm -f "$jar"
    . ./.env
    token=$(get -c "$jar" "https://$D/phpmyadmin/" | sed -n 's/.*name="token" value="\([^"]*\)".*/\1/p' | head -1)
    get -L -b "$jar" -c "$jar" -o "$work/pma.html" "https://$D/phpmyadmin/index.php?route=/" \
        --data-urlencode "pma_username=$DB_USER" --data-urlencode "pma_password=$DB_PASSWORD" \
        --data-urlencode "server=1" --data-urlencode "token=$token"
    grep -q 'logged_in:true\|"logged_in":true' "$work/pma.html"
}
check "connexion à la base via phpMyAdmin"     pma_login

wpcli post create --post_title=article-temoin --post_status=publish >/dev/null
ids=$(docker compose ps -q | sort)
docker compose up -d >/dev/null 2>&1
wait_ready
check "relancer ne recrée aucun conteneur"     [ "$ids" = "$(docker compose ps -q | sort)" ]
docker compose down >/dev/null 2>&1
docker compose up -d >/dev/null 2>&1
wait_ready
check "l'article survit à la recréation"       sh -c "docker compose run --rm -T --entrypoint wp wordpress-install post list --field=post_title 2>/dev/null | grep -q article-temoin"

[ "$fails" -eq 0 ] && echo "Tout est bon" || { echo "$fails échec(s)"; exit 1; }
