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
    until code 200 "https://$D/" 2>/dev/null; do
        i=$((i + 1)); [ $i -lt 90 ] || { docker compose ps -a; docker compose logs --tail 30; exit 1; }
        sleep 2
    done
}
inside() { svc=$1; shift; docker compose exec -T "$svc" "$@"; }
info() { docker inspect --format "$2" "$(docker compose ps -aq "$1")"; }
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

needs_secrets() { ! docker compose --env-file /dev/null config -q; }
check "sans ses secrets, la stack refuse de démarrer" needs_secrets

# --- Conteneurs séparés, réseaux et volumes ---

four_running() { [ "$(docker compose ps --services --status running | sort | xargs)" = "mariadb nginx phpmyadmin wordpress" ]; }
check "un conteneur par service, tous démarrés" four_running

only_web_ports() {
    ports=$(docker ps --filter "label=com.docker.compose.project=$COMPOSE_PROJECT_NAME" --format '{{.Ports}}' |
        grep -o ':[0-9]*->' | tr -d ':>-' | sort -u | xargs)
    [ "$ports" = "443 80" ]
}
check "seuls les ports 80 et 443 sont ouverts" only_web_ports

# WordPress joint la base, nginx ne la joint ni par son nom, ni par son adresse.
db_isolated() {
    ip=$(info mariadb '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}') && [ -n "$ip" ] &&
        inside wordpress nc -z -w 3 "$ip" 3306 &&
        ! inside nginx getent hosts mariadb &&
        ! inside nginx nc -z -w 3 "$ip" 3306
}
check "nginx ne peut pas joindre MariaDB"      db_isolated

# Sans route par défaut (destination 00000000), un conteneur ne sort pas de son réseau.
has_way_out() { inside "$1" cat /proc/net/route | awk '$2 == "00000000" { found = 1 } END { exit !found }'; }
db_offline() { has_way_out nginx && ! has_way_out mariadb; }
check "MariaDB n'a pas accès à internet"       db_offline

volume_of() { # volume_of service dossier volume
    [ "$(info "$1" "{{range .Mounts}}{{if eq .Destination \"$2\"}}{{.Type}} {{.Name}}{{end}}{{end}}")" = "volume ${COMPOSE_PROJECT_NAME}_$3" ]
}
data_in_volumes() { volume_of mariadb /var/lib/mysql db_data && volume_of wordpress /var/www/html wp_data; }
check "la base et les fichiers sont dans des volumes" data_in_volumes

# --- Protections de nginx ---

# Le fichier existe vraiment : c'est nginx qui refuse de l'exécuter.
no_php_in_uploads() {
    inside wordpress sh -c 'mkdir -p wp-content/uploads && echo "<?php echo 1;" > wp-content/uploads/test.php' &&
        code 403 "https://$D/wp-content/uploads/test.php"
}
check "un PHP envoyé comme image ne s'exécute pas" no_php_in_uploads
hidden_refused() { inside wordpress sh -c 'echo x > .cache-test' && code 403 "https://$D/.cache-test"; }
check "les fichiers cachés sont refusés"       hidden_refused

# --- Connexions ---

wp_login() {
    jar=$work/wpjar; rm -f "$jar"
    . ./.env
    get -o /dev/null -c "$jar" "https://$D/wp-login.php"
    get -L -b "$jar" -c "$jar" -o "$work/admin.html" "https://$D/wp-login.php" \
        --data-urlencode "log=$WP_ADMIN_USER" --data-urlencode "pwd=$WP_ADMIN_PASSWORD" \
        --data-urlencode "redirect_to=https://$D/wp-admin/" --data "testcookie=1"
    grep -q wpadminbar "$work/admin.html"
}
check "connexion à l'administration WordPress" wp_login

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

# --- Contenu, redémarrages et conservation des données ---

wpcli post create --post_title=article-temoin --post_status=publish >/dev/null
# Une vraie image PNG d'un pixel, envoyée dans la médiathèque.
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
image=$(docker compose run --rm -T --entrypoint sh wordpress-install -c \
    "echo $png | base64 -d > /tmp/image.png && id=\$(wp media import /tmp/image.png --porcelain) && wp post get \$id --field=guid" 2>/dev/null) || image=
image_ok() { [ -n "$image" ] && [ "$(get -o /dev/null -w '%{http_code} %{content_type}' "$image")" = "200 image/png" ]; }
article_ok() { for _ in 1 2 3; do contains "https://$D/" article-temoin || return 1; done; }
check "une image envoyée s'affiche"            image_ok
check "l'article reste le même en rechargeant" article_ok

ids=$(docker compose ps -q | sort)
docker compose up -d >/dev/null 2>&1
wait_ready
check "relancer ne recrée aucun conteneur"     [ "$ids" = "$(docker compose ps -q | sort)" ]

started() { for svc in mariadb phpmyadmin nginx; do info "$svc" '{{.State.StartedAt}}'; done; }
restart_one() {
    others=$(started); before=$(info wordpress '{{.State.StartedAt}}')
    docker compose restart wordpress && [ "$others" = "$(started)" ] &&
        [ "$before" != "$(info wordpress '{{.State.StartedAt}}')" ]
}
check "un conteneur redémarre sans les autres" restart_one
wait_ready

# On arrête le processus principal de chaque conteneur : Docker doit tout relancer seul.
for svc in mariadb wordpress phpmyadmin nginx; do inside "$svc" sh -c 'kill 1' >/dev/null 2>&1 || true; done
crash_recovered() {
    i=0
    for svc in mariadb wordpress phpmyadmin nginx; do
        until [ "$(info "$svc" '{{.RestartCount}}')" -ge 1 ]; do
            i=$((i + 1)); [ $i -lt 30 ] || return 1
            sleep 1
        done
    done
    i=0
    until four_running && code 200 "https://$D/" && code 200 "https://$D/phpmyadmin/"; do
        i=$((i + 1)); [ $i -lt 30 ] || return 1
        sleep 2
    done
}
check "les conteneurs plantés redémarrent seuls" crash_recovered

docker compose stop >/dev/null 2>&1
docker compose up -d >/dev/null 2>&1
wait_ready
check "tout se relance en une commande"        four_running

docker compose down >/dev/null 2>&1
docker compose up -d >/dev/null 2>&1
wait_ready
check "l'article survit à la recréation"       article_ok
check "l'image survit à la recréation"         image_ok

[ "$fails" -eq 0 ] && echo "Tout est bon" || { echo "$fails échec(s)"; exit 1; }
