variable "region" {
  description = "Région AWS. Doit être celle autorisée par la policy de cloud1-deployer."
  type        = string
}

variable "availability_zone" {
  description = "Zone de disponibilité où créer les serveurs."
  type        = string
}

variable "instance_type" {
  description = "Gabarit des serveurs (processeurs et mémoire)."
  type        = string
}

variable "disk_size_gb" {
  description = "Taille du disque de chaque serveur, en Go."
  type        = number

  validation {
    condition     = var.disk_size_gb >= 8
    error_message = "L'image Ubuntu demande au moins 8 Go."
  }
}

variable "duckdns_names" {
  description = "Sous-domaines DuckDNS, sans .duckdns.org. Un serveur est créé par nom."
  type        = set(string)

  validation {
    condition     = length(var.duckdns_names) > 0 && alltrue([for n in var.duckdns_names : can(regex("^[a-z0-9-]+$", n))])
    error_message = "Il faut au moins un nom, en minuscules, chiffres et tirets, sans .duckdns.org."
  }
}
