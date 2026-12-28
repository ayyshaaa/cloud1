#!/bin/sh
# Installe Terraform et Ansible dans le dossier du projet, sans sudo.
# Un Terraform déjà présent sur la machine est réutilisé.
set -eu
cd "$(dirname "$0")/.."

TERRAFORM_VERSION=1.17.3
mkdir -p .tools

if [ ! -x .tools/terraform ]; then
    if command -v terraform >/dev/null; then
        ln -s "$(command -v terraform)" .tools/terraform
    else
        case "$(uname -m)" in
            x86_64) arch=amd64 ;;
            aarch64 | arm64) arch=arm64 ;;
            *) echo "Processeur non géré : $(uname -m)" >&2; exit 1 ;;
        esac
        os=$(uname -s | tr '[:upper:]' '[:lower:]')
        zip="terraform_${TERRAFORM_VERSION}_${os}_${arch}.zip"
        url="https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}"
        echo "Téléchargement de Terraform ${TERRAFORM_VERSION}"
        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT
        curl -fsSL -o "$tmp/$zip" "$url/$zip"
        curl -fsSL -o "$tmp/sums" "$url/terraform_${TERRAFORM_VERSION}_SHA256SUMS"
        # Le fichier reçu doit être exactement celui publié par HashiCorp.
        expected=$(awk -v f="$zip" '$2 == f { print $1 }' "$tmp/sums")
        actual=$(python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$tmp/$zip")
        [ -n "$expected" ] && [ "$expected" = "$actual" ] || { echo "Somme de contrôle incorrecte" >&2; exit 1; }
        python3 -m zipfile -e "$tmp/$zip" "$tmp/out"
        install -m 755 "$tmp/out/terraform" .tools/terraform
    fi
fi

if [ ! -x .venv/bin/ansible-playbook ]; then
    echo "Installation d'Ansible (une à deux minutes)"
    python3 -m venv .venv || {
        rm -rf .venv
        echo "Le module venv de Python manque. Sur Ubuntu : sudo apt install python3-venv" >&2
        exit 1
    }
    .venv/bin/pip install --quiet --disable-pip-version-check -r requirements.txt
fi
