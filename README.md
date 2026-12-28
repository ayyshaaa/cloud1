# Cloud-1

Déploiement automatisé d'un site WordPress sur AWS.

État : la stack Docker (`app/`) et la création des serveurs (`terraform/`) sont prêtes. Ansible arrive ensuite.

## La stack (`app/`)

| Conteneur | Image | Rôle |
| --- | --- | --- |
| `nginx` | `nginx:1.30-alpine` | Seul point d'entrée (ports 80 et 443), TLS, aiguillage par URL |
| `wordpress` | `wordpress:7.2-php8.4-fpm-alpine` | Exécute le PHP du site |
| `wordpress-install` | `wordpress:cli-php8.4` | Installe le site au premier déploiement, puis s'arrête |
| `phpmyadmin` | `phpmyadmin:5.2-apache` | Administration de la base, sur `/phpmyadmin/` |
| `mariadb` | `mariadb:11.8` | Base de données, sur un réseau sans accès à internet |

Les données vivent dans deux volumes, `db_data` et `wp_data`.
Les variables attendues sont dans `app/.env.example`. nginx attend `fullchain.pem` et `privkey.pem` dans `app/certs/`.

## Tester en local

```
./app/tests/test_stack.sh
```

Le script utilise des mots de passe jetables et un certificat auto-signé, vérifie la stack, puis supprime tout. Il faut Docker, openssl, et les ports 80 et 443 libres.

## Les serveurs (`terraform/`)

| Fichier | Contenu |
| --- | --- |
| `terraform.tfvars` | Les choix : région, zone, type de VM, disque, noms DuckDNS |
| `versions.tf` | Versions des plugins et connexion à AWS |
| `variables.tf` | Les paramètres acceptés et leurs contrôles |
| `main.tf` | Clé SSH, pare-feu, serveurs, inventaire Ansible |
| `outputs.tf` | Ce qui s'affiche à la fin : adresses et commandes SSH |

Un serveur est créé par nom dans `duckdns_names`.

Dans un terminal Linux ou WSL, donner les clés AWS (rien ne s'affiche pour la clé secrète) :

```
read -p "Access Key ID : " AWS_ACCESS_KEY_ID
read -s -p "Secret Access Key : " AWS_SECRET_ACCESS_KEY; echo
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
```

Puis :

```
cd terraform
terraform init      # une seule fois
terraform plan      # montre ce qui va être créé
terraform apply     # crée les serveurs
terraform destroy   # supprime tout
```

Le state est local : lancer `terraform destroy` avant de quitter la machine, sinon les serveurs restent allumés et il faut les supprimer dans la console.

## Utilisation de l'IA

Les fichiers de ce dépôt ont été écrits par Claude (Anthropic) à partir des choix d'Aïcha et de son projet Inception.
