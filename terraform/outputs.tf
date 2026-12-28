output "sites" {
  description = "Adresse de chaque site, une fois Ansible passé."
  value       = { for name, server in aws_instance.web : "https://${name}.duckdns.org" => server.public_ip }
}

output "ssh" {
  description = "Commande pour se connecter à chaque serveur."
  value       = { for name, server in aws_instance.web : name => "ssh -i .ssh/cloud1.pem ubuntu@${server.public_ip}" }
}
