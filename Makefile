TERRAFORM := ../.tools/terraform
PLAYBOOK  := ../.venv/bin/ansible-playbook
VAULT     := ansible/group_vars/all/vault.yml
WITH_KEYS := ../scripts/with_aws_keys.sh

# Tout faire : créer les serveurs, puis les configurer.
all: servers site
	@echo "Pense à lancer 'make destroy' avant de quitter cette machine."

tools:
	@./scripts/install_tools.sh

# Montre ce que Terraform va créer, sans rien toucher.
plan: tools
	cd terraform && $(TERRAFORM) init -input=false && $(WITH_KEYS) $(TERRAFORM) plan

servers: tools
	cd terraform && $(TERRAFORM) init -input=false && $(WITH_KEYS) $(TERRAFORM) apply

# make site ROLE=nginx : ne déploie qu'une partie, sur un serveur déjà installé.
site: tools
	@test -f $(VAULT) || { echo "Pas de vault : lance d'abord 'make vault'."; exit 1; }
	cd ansible && $(PLAYBOOK) site.yml --ask-vault-pass $(if $(ROLE),--tags $(ROLE))

destroy: tools
	cd terraform && $(WITH_KEYS) $(TERRAFORM) destroy
	@echo "Serveurs supprimés. Si tu avais exporté tes clés AWS, efface-les de ce terminal :"
	@echo "  unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY"

vault: tools
	@./scripts/create_vault.sh

vault-edit: tools
	cd ansible && ../.venv/bin/ansible-vault edit group_vars/all/vault.yml

# Teste la stack Docker en local, sans AWS.
test:
	./app/tests/test_stack.sh

.PHONY: all tools plan servers site destroy vault vault-edit test
