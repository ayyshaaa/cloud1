# --- Ce qui existe déjà et qu'on se contente de lire ---

# Dernière image Ubuntu 22.04 publiée par Canonical (099720109477 est leur compte AWS).
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd*/ubuntu-jammy-22.04-amd64-server-*"]
  }
}

# Réseau créé par défaut par AWS dans chaque région. Ses sous-réseaux donnent
# une adresse IP publique à chaque serveur.
data "aws_vpc" "default" {
  default = true
}

data "aws_subnet" "default" {
  vpc_id            = data.aws_vpc.default.id
  availability_zone = var.availability_zone
  default_for_az    = true
}

# --- Clé SSH : une nouvelle à chaque déploiement, supprimée par destroy ---

resource "tls_private_key" "ssh" {
  algorithm = "ED25519"
}

resource "aws_key_pair" "ssh" {
  key_name_prefix = "cloud1-"
  public_key      = tls_private_key.ssh.public_key_openssh
}

resource "local_sensitive_file" "ssh_private_key" {
  content         = tls_private_key.ssh.private_key_openssh
  filename        = "${path.module}/../.ssh/cloud1.pem"
  file_permission = "0600"
}

# --- Pare-feu : tout ce qui n'est pas autorisé ici est bloqué ---

resource "aws_security_group" "web" {
  name_prefix = "cloud1-"
  description = "Cloud-1: SSH, HTTP and HTTPS only"
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "allowed" {
  for_each = { ssh = 22, http = 80, https = 443 }

  security_group_id = aws_security_group.web.id
  description       = each.key
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
}

# Les serveurs peuvent sortir : mises à jour, images Docker, Let's Encrypt.
resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.web.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# --- Serveurs : un par sous-domaine DuckDNS ---

resource "aws_instance" "web" {
  for_each = var.duckdns_names

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = data.aws_subnet.default.id
  vpc_security_group_ids = [aws_security_group.web.id]
  key_name               = aws_key_pair.ssh.key_name

  root_block_device {
    volume_type = "gp3"
    volume_size = var.disk_size_gb
  }

  # Sans ça, une instance t3 qui dépasse son quota de processeur est facturée en plus.
  dynamic "credit_specification" {
    for_each = startswith(var.instance_type, "t") ? [1] : []
    content {
      cpu_credits = "standard"
    }
  }

  # Impose la version protégée du service de métadonnées (IMDSv2).
  metadata_options {
    http_tokens = "required"
  }

  tags = {
    Name = each.key
  }

  # Une nouvelle image Ubuntu ne doit pas faire recréer un serveur en service :
  # ses données seraient perdues.
  lifecycle {
    ignore_changes = [ami]
  }
}

# --- Passage de relais à Ansible ---

resource "local_file" "inventory" {
  filename        = "${path.module}/../ansible/inventory.yml"
  file_permission = "0644"
  content = yamlencode({
    web = {
      hosts = {
        for name, server in aws_instance.web : name => {
          ansible_host = server.public_ip
          duckdns_name = name
        }
      }
      vars = {
        ansible_user                 = "ubuntu"
        ansible_ssh_private_key_file = abspath(local_sensitive_file.ssh_private_key.filename)
      }
    }
  })
}
