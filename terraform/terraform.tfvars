# Les choix d'architecture du projet. Aucun secret dans ce fichier.
region            = "eu-west-3" # Paris
availability_zone = "eu-west-3a"
instance_type     = "t3.small" # 2 vCPU, 2 Go de RAM
disk_size_gb      = 16

# Un serveur par nom : en garder un seul pour ne créer qu'un serveur.
duckdns_names = ["cloud2ff7", "cloud2ff7remastered"]
