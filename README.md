# Cloud-1

Déploiement automatisé d'un site WordPress sur AWS.

Terraform crée les serveurs, Ansible les configure, Docker Compose y fait tourner WordPress, phpMyAdmin et MariaDB derrière nginx.

## Vue d'ensemble

### L'infrastructure sur AWS

![Infrastructure AWS](docs/infra-aws.svg)

Une requête suit ce trajet :

1. Le navigateur demande à DuckDNS l'adresse IP du serveur, et la reçoit (1').
2. La requête entre dans le VPC par l'internet gateway, passe l'ACL du sous-réseau, puis le security group, et arrive sur l'instance EC2.
3. La réponse repart par le même chemin.

Le schéma montre une requête en HTTPS. Si le visiteur arrive en HTTP, sur le port 80, nginx répond par une redirection (301) vers l'adresse en `https://`, et le navigateur refait sa requête sur le port 443.

Ansible peut se connecter en SSH parce que le security group et ufw ouvrent le port 22, et que Terraform a donné à AWS la clé publique installée sur chaque instance. La clé privée reste dans `.ssh/`, sur la machine qui lance `make`.

### Les conteneurs dans une instance EC2

![Conteneurs, réseaux Docker et volumes](docs/stack-docker.svg)

`wordpress` et `phpmyadmin` sont dans les deux réseaux : ils reçoivent les requêtes de nginx et interrogent la base. nginx, lui, ne peut pas joindre `mariadb`.

Les conteneurs s'exécutent avec le processeur et la mémoire de l'instance. Le disque EBS garde leurs images et leurs volumes ; seules les données des volumes survivent à la suppression d'un conteneur.

Chaque instance EC2 a son propre disque EBS. Il survit à un redémarrage et à un arrêt (stop) de l'instance, mais il est supprimé avec elle (réglage par défaut `delete_on_termination`), par exemple par `make destroy`.

## Déployer

Il faut Linux ou WSL, `make`, `curl`, Python 3 avec `venv`, un client SSH, et le dossier du projet dans le système de fichiers Linux (pas `/mnt/c`). Terraform et Ansible sont installés dans le dossier du projet, sans sudo.

```
make           # crée les serveurs, puis les configure
make destroy   # supprime tout, à lancer avant de quitter la machine
```

`make` demande les clés AWS, une confirmation, puis le mot de passe du vault. Le state est local : sans `make destroy`, les serveurs restent allumés et il faut les supprimer dans la console.

| Autre commande | Effet |
| --- | --- |
| `make plan` | Montre ce que Terraform va créer, sans rien toucher |
| `make servers` | Crée les serveurs seulement |
| `make site` | Configure les serveurs seulement. Peut être relancé sans risque |
| `make vault-edit` | Ouvre le coffre chiffré pour lire ou modifier les secrets. Demande son mot de passe |
| `make vault` | Crée un nouveau coffre. Inutile pour déployer : celui du projet est déjà dans le dépôt, chiffré |
| `make test` | Teste la stack Docker en local, sans AWS |

Pour ne pas retaper les clés AWS à chaque commande, les exporter une fois dans le terminal. Lancer ces lignes **une par une** : après chaque `read`, coller la valeur demandée (l'Access Key ID, puis la Secret Access Key) et appuyer sur Entrée. Rien ne s'affiche pour la seconde.

```
read -r AWS_ACCESS_KEY_ID
read -rs AWS_SECRET_ACCESS_KEY
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
```

Les clés restent en mémoire dans ce terminal seulement, et disparaissent quand on le ferme. Pour les effacer avant : `unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY`. Ne pas écrire `export AWS_SECRET_ACCESS_KEY=...` avec la valeur : elle serait enregistrée dans l'historique du terminal.

## La stack (`app/`)

| Conteneur | Image | Rôle |
| --- | --- | --- |
| `nginx` | `nginx:1.30-alpine` | Seul point d'entrée (ports 80 et 443), TLS, aiguillage par URL |
| `wordpress` | `wordpress:7.2-php8.4-fpm-alpine` | Exécute le PHP du site |
| `wordpress-install` | `wordpress:cli-php8.4` | Tâche ponctuelle : installe le site au premier déploiement |
| `certbot` | `certbot/certbot:v5.12.1` | Tâche ponctuelle : obtient et renouvelle le certificat |
| `phpmyadmin` | `phpmyadmin:5.2-fpm-alpine` | Exécute le PHP de phpMyAdmin, pour administrer la base sur `/phpmyadmin/` |
| `mariadb` | `mariadb:11.8` | Base de données, sur un réseau sans accès à internet |

La stack utilise trois volumes Docker, rangés sur le disque de la VM, en dehors des conteneurs :

| Volume | Contenu | Qui l'utilise |
| --- | --- | --- |
| `db_data` | La base de données : articles, comptes, réglages | `mariadb` |
| `wp_data` | Les fichiers de WordPress, dont les images envoyées | `wordpress`, et `nginx` en lecture seule |
| `pma_data` | Le programme phpMyAdmin, sans aucune donnée du site | `phpmyadmin`, et `nginx` en lecture seule |

`wp_data` et `pma_data` sont partagés avec nginx, car les conteneurs `wordpress` et `phpmyadmin` ne savent qu'exécuter du PHP. nginx leur transmet les pages `.php` et envoie lui-même le CSS, le JavaScript et les images. Il lui faut donc les mêmes fichiers.

Docker remplit `pma_data` une seule fois, à sa création. Pour changer de version de phpMyAdmin sur une VM existante, il faut aussi supprimer ce volume : il ne contient aucune donnée.

Les variables attendues sont dans `app/.env.example`.

Le certificat (`fullchain.pem`) et sa clé privée (`privkey.pem`) ne sont pas dans le dépôt : Ansible crée le dossier `/opt/cloud1/certs/` sur chaque VM, avec un certificat provisoire, puis certbot y copie celui de Let's Encrypt.

## Les serveurs (`terraform/`)

| Fichier | Contenu |
| --- | --- |
| `terraform.tfvars` | Les choix : région, zone, type de VM, disque, noms DuckDNS |
| `versions.tf` | Versions des plugins et connexion à AWS |
| `variables.tf` | Les paramètres acceptés et leurs contrôles |
| `main.tf` | Clé SSH, pare-feu, serveurs, inventaire Ansible |
| `outputs.tf` | Ce qui s'affiche à la fin : adresses et commandes SSH |

Un serveur est créé par nom dans `duckdns_names`.

## La configuration (`ansible/`)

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

Pour ne déployer qu'une partie sur un serveur déjà installé : `make site ROLE=nginx`, avec n'importe quel nom de rôle du tableau. Compose démarre aussi les services dont elle dépend s'ils sont arrêtés.

Les réglages publics sont dans `group_vars/all/main.yml`, les secrets dans `group_vars/all/vault.yml` (chiffré, son contenu est décrit dans `vault.example.yml`).

`letsencrypt_staging` vaut `true` pour les essais : le navigateur affiche un avertissement. Passer à `false` pour un vrai certificat. Let's Encrypt en délivre 5 par semaine au plus pour un même nom.

Le certificat se renouvelle tout seul : le rôle `tls` installe une tâche planifiée (`cron`) sur la VM, dans `/etc/cron.d/cloud1-certificat`. Chaque nuit, elle lance `certbot`, qui ne fait rien tant que le certificat est encore récent, puis nginx recharge sa configuration.

## Les scripts

On ne les lance pas à la main : `make` et Ansible s'en chargent.

| Script | Lancé par | Ce qu'il fait |
| --- | --- | --- |
| `scripts/install_tools.sh` | Toutes les commandes `make` sauf `make test` | Installe Terraform dans `.tools/` et Ansible dans `.venv/`, sans sudo. Vérifie que le Terraform téléchargé est bien celui publié par HashiCorp. Réutilise celui de la machine s'il existe. Ne fait rien si tout est déjà installé |
| `scripts/create_vault.sh` | `make vault` | Demande le token DuckDNS et deux emails, tire quatre mots de passe au hasard, puis chiffre le tout dans `vault.yml`. Refuse d'écraser un vault existant |
| `scripts/with_aws_keys.sh` | `make`, `make plan`, `make servers`, `make destroy` | Demande les clés AWS si elles ne sont pas déjà dans l'environnement, puis lance Terraform avec. La clé secrète ne s'affiche pas et rien n'est écrit sur le disque |
| `app/wordpress/install.sh` | Le rôle Ansible `wordpress`, dans le conteneur `wordpress-install` | Crée le site, le compte admin et le second compte. Ne change rien si c'est déjà fait |
| `app/tests/test_stack.sh` | `make test` | Démarre la stack en local avec des mots de passe jetables, vérifie les exigences du sujet, puis supprime tout |

## Utilisation de l'IA

Les fichiers de ce dépôt ont été écrits par Claude (Anthropic) à partir des choix d'Aïcha et de son projet Inception.
