terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

# Les clés AWS ne sont jamais écrites ici. Terraform les lit dans les variables
# d'environnement AWS_ACCESS_KEY_ID et AWS_SECRET_ACCESS_KEY.
provider "aws" {
  region = var.region

  # Étiquettes posées automatiquement sur toutes les ressources.
  default_tags {
    tags = {
      Project   = "cloud1"
      ManagedBy = "terraform"
    }
  }
}
