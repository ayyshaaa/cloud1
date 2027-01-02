# Cloud-1

Déploiement automatisé d'un site WordPress sur AWS.

Terraform crée les serveurs et Ansible les configure. Docker Compose y fait ensuite tourner WordPress, phpMyAdmin et MariaDB derrière nginx.

## Vue d'ensemble

### L'infrastructure sur AWS

![Infrastructure AWS](docs/infra-aws.svg)

Trajet d'une requête :

1. Le navigateur demande l'adresse IP du serveur à DuckDNS, qui la lui renvoie (1').
2. La requête entre dans le VPC par l'internet gateway. Elle passe l'ACL du sous-réseau, puis le security group, avant d'arriver sur l'instance EC2.
3. La réponse repart par le même chemin.

Le schéma montre une requête en HTTPS. Quand un visiteur arrive en HTTP, sur le port 80, nginx le redirige (301) vers l'adresse en `https://` et le navigateur refait sa requête sur le port 443.

Ansible peut se connecter en SSH parce que le port 22 est ouvert dans le security group et dans ufw, et parce que la clé publique donnée à AWS par Terraform est installée sur chaque instance. La clé privée reste dans `.ssh/`, sur la machine qui lance `make`.

### Les conteneurs dans une instance EC2

![Conteneurs, réseaux Docker et volumes](docs/stack-docker.svg)

`wordpress` et `phpmyadmin` sont dans les deux réseaux, car ils reçoivent les requêtes de nginx et interrogent la base. nginx ne peut pas joindre `mariadb`.

Les conteneurs utilisent le processeur et la mémoire de l'instance pour s'exécuter. Leurs images et leurs volumes sont sur le disque EBS. Quand on supprime un conteneur, seules les données des volumes survivent.

Chaque instance EC2 a son propre disque EBS, qui survit à un redémarrage ou à un arrêt (stop). Si on supprime l'instance, par exemple avec `make destroy`, son disque est supprimé aussi (réglage par défaut `delete_on_termination`).

## Déployer

Il faut Linux ou WSL, avec `make`, `curl`, Python 3 et `venv`, et un client SSH. Le dossier du projet doit être dans le système de fichiers Linux (pas dans `/mnt/c`). Terraform et Ansible s'y installent sans sudo.

```
make           # crée les serveurs, puis les configure
make destroy   # supprime tout, à lancer avant de quitter la machine
```

`make` demande les clés AWS, une confirmation, puis le mot de passe du vault. Le state est local. Si on quitte la machine sans `make destroy`, les serveurs restent allumés et il faut les supprimer dans la console.

| Autre commande | Effet |
| --- | --- |
| `make plan` | Montre ce que Terraform va créer, sans rien toucher |
| `make servers` | Crée les serveurs seulement |
| `make site` | Configure les serveurs seulement. Peut être relancé sans risque |
| `make vault-edit` | Ouvre le coffre chiffré pour lire ou modifier les secrets. Demande son mot de passe |
| `make vault` | Crée un nouveau coffre. Inutile pour déployer, car celui du projet est déjà dans le dépôt, chiffré |
| `make test` | Teste la stack Docker en local, sans AWS |

On peut exporter les clés AWS une fois dans le terminal pour ne pas les retaper à chaque commande. Il faut lancer ces lignes **une par une**. Après chaque `read`, coller la valeur demandée (l'Access Key ID, puis la Secret Access Key) et appuyer sur Entrée. La seconde ne s'affiche pas.

```
read -r AWS_ACCESS_KEY_ID
read -rs AWS_SECRET_ACCESS_KEY
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
```

Les clés restent en mémoire dans ce terminal seulement et disparaissent quand on le ferme. Pour les effacer avant, lancer `unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY`. Il ne faut pas écrire la valeur dans `export AWS_SECRET_ACCESS_KEY=...`, car elle serait enregistrée dans l'historique du terminal.

## La stack (`app/`)

| Conteneur | Image | Rôle |
| --- | --- | --- |
| `nginx` | `nginx:1.30-alpine` | Seul point d'entrée (ports 80 et 443), TLS, aiguillage par URL |
| `wordpress` | `wordpress:7.2-php8.4-fpm-alpine` | Exécute le PHP du site |
| `wordpress-install` | `wordpress:cli-php8.4` | Tâche ponctuelle : installe le site au premier déploiement |
| `certbot` | `certbot/certbot:v5.12.1` | Tâche ponctuelle : obtient et renouvelle le certificat |
| `phpmyadmin` | `phpmyadmin:5.2-fpm-alpine` | Exécute le PHP de phpMyAdmin, pour administrer la base sur `/phpmyadmin/` |
| `mariadb` | `mariadb:11.8` | Base de données, sur un réseau sans accès à internet |

Les trois volumes Docker de la stack sont sur le disque de la VM, en dehors des conteneurs :

| Volume | Contenu | Qui l'utilise |
| --- | --- | --- |
| `db_data` | La base de données : articles, comptes, réglages | `mariadb` |
| `wp_data` | Les fichiers de WordPress, dont les images envoyées | `wordpress`, et `nginx` en lecture seule |
| `pma_data` | Le programme phpMyAdmin, sans aucune donnée du site | `phpmyadmin`, et `nginx` en lecture seule |

Les conteneurs `wordpress` et `phpmyadmin` ne savent qu'exécuter du PHP. nginx leur transmet donc les pages `.php`, mais envoie lui-même le CSS, le JavaScript et les images. Comme il lui faut les mêmes fichiers, `wp_data` et `pma_data` sont partagés avec lui.

Docker ne remplit `pma_data` qu'à sa création. Pour changer de version de phpMyAdmin sur une VM existante, il faut donc aussi supprimer ce volume, qui ne contient aucune donnée.

Les variables attendues sont dans `app/.env.example`.

Le certificat (`fullchain.pem`) et sa clé privée (`privkey.pem`) ne sont pas dans le dépôt. Sur chaque VM, Ansible crée le dossier `/opt/cloud1/certs/` et y met un certificat provisoire, que certbot remplace ensuite par celui de Let's Encrypt.

## Les serveurs (`terraform/`)

| Fichier | Contenu |
| --- | --- |
| `terraform.tfvars` | Les choix : région, zone, type de VM, disque, noms DuckDNS |
| `versions.tf` | Versions des plugins et connexion à AWS |
| `variables.tf` | Les paramètres acceptés et leurs contrôles |
| `main.tf` | Clé SSH, pare-feu, serveurs, inventaire Ansible |
| `outputs.tf` | Ce qui s'affiche à la fin : adresses et commandes SSH |

Terraform crée un serveur pour chaque nom de `duckdns_names`.

## La configuration (`ansible/`)

Ansible impose une partie des noms de fichiers. `site.yml` est le point d'entrée : il liste les rôles à lancer, dans l'ordre. `inventory.yml`, créé par Terraform, contient les adresses des serveurs. Chaque rôle a son dossier dans `roles/`, où Ansible lit automatiquement le fichier `main.yml` de chaque sous-dossier :

```
roles/<rôle>/
  tasks/main.yml      # les étapes du rôle
  handlers/main.yml   # les actions lancées seulement si quelque chose a changé, comme redémarrer nginx
  defaults/main.yml   # les valeurs par défaut des variables du rôle
  templates/*.j2      # les fichiers à trous, remplis avec les variables (Jinja2)
```

Seul `tasks/` est présent dans tous les rôles, les autres sous-dossiers sont là si le rôle en a besoin. Les variables communes à tous les serveurs sont dans `group_vars/all/`.

| Rôle | Ce qu'il fait |
| --- | --- |
| `base` | Paquets de base, pare-feu `ufw` (22, 80, 443) |
| `docker` | Docker et Docker Compose, démarrés à chaque reboot |
| `duckdns` | Fait pointer le nom de domaine vers le serveur |
| `stack` | Ce que les services partagent : `docker-compose.yml` et le `.env`, écrit depuis le vault |
| `mariadb` | Démarre la base de données et attend qu'elle soit prête |
| `wordpress` | Démarre WordPress, puis crée le site et les comptes s'ils n'existent pas |
| `phpmyadmin` | Démarre phpMyAdmin |
| `nginx` | Configuration, certificat provisoire et démarrage de nginx |
| `tls` | Certificat Let's Encrypt et renouvellement chaque nuit |

Sur un serveur déjà installé, on peut ne déployer qu'une partie avec `make site ROLE=nginx`, ou n'importe quel autre rôle du tableau. Si les services dont elle dépend sont arrêtés, Compose les démarre aussi.

Les réglages publics sont dans `group_vars/all/main.yml`. Les secrets sont chiffrés dans `group_vars/all/vault.yml`, dont le contenu est décrit dans `vault.example.yml`.

**ATTENTION :** si `letsencrypt_staging` vaut `false`, chaque déploiement neuf demande un vrai certificat, et Let's Encrypt n'en délivre que 5 par semaine pour un même nom. Pour les essais, laisser `true` : le certificat est un faux et le navigateur affiche un avertissement.

Le certificat se renouvelle tout seul grâce à une tâche planifiée (`cron`) que le rôle `tls` installe sur la VM, dans `/etc/cron.d/cloud1-certificat`. Elle lance `certbot` chaque nuit, puis nginx recharge sa configuration. Tant que le certificat est encore récent, `certbot` ne fait rien.

## Les scripts

`make` et Ansible lancent ces scripts, on n'a pas à le faire à la main.

| Script | Lancé par | Ce qu'il fait |
| --- | --- | --- |
| `scripts/install_tools.sh` | Toutes les commandes `make` sauf `make test` | Installe Terraform dans `.tools/` et Ansible dans `.venv/`, sans sudo. Vérifie que le Terraform téléchargé est bien celui publié par HashiCorp. Réutilise celui de la machine s'il existe. Ne fait rien si tout est déjà installé |
| `scripts/create_vault.sh` | `make vault` | Demande le token DuckDNS et deux emails, tire quatre mots de passe au hasard, puis chiffre le tout dans `vault.yml`. Refuse d'écraser un vault existant |
| `scripts/with_aws_keys.sh` | `make`, `make plan`, `make servers`, `make destroy` | Demande les clés AWS si elles ne sont pas déjà dans l'environnement, puis lance Terraform avec. La clé secrète ne s'affiche pas et rien n'est écrit sur le disque |
| `app/wordpress/install.sh` | Le rôle Ansible `wordpress`, dans le conteneur `wordpress-install` | Crée le site, le compte admin et le second compte. Ne change rien si c'est déjà fait |
| `app/tests/test_stack.sh` | `make test` | Démarre la stack en local avec des mots de passe jetables, vérifie les exigences du sujet, puis supprime tout |

## Utilisation de l'IA

Claude (Anthropic) a écrit les fichiers de ce dépôt à partir des choix d'Aïcha et de son projet Inception.
