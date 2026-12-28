# Cloud-1

Déploiement automatisé d'un site WordPress sur AWS.

État : la stack Docker est prête (`app/`). Terraform et Ansible arrivent ensuite.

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

## Utilisation de l'IA

Les fichiers de ce dépôt ont été écrits par Claude (Anthropic) à partir des choix d'Aïcha et de son projet Inception.
