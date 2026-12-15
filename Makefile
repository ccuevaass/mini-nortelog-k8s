# Makefile de mini-nortelog-k8s
# Arranque completo: cp .env.example .env && make cluster secret deploy test

# Las órdenes empiezan por ">" en vez de tabulador
.RECIPEPREFIX = >
.DEFAULT_GOAL := help

CLUSTER := mini-nortelog
CONFIG  := k3d/cluster.yaml

.PHONY: help cluster stop start destroy

help: ## Muestra los objetivos disponibles
> @grep -E '^[a-z-]+:.*## ' Makefile | awk 'BEGIN {FS = ":.*## "} {printf "  %-10s %s\n", $$1, $$2}'

cluster: ## Crea el clúster desde k3d/cluster.yaml
> k3d cluster create --config $(CONFIG)
> kubectl wait --for=condition=Ready nodes --all --timeout=120s
> until kubectl -n kube-system get deployment traefik >/dev/null 2>&1; do sleep 3; done
> kubectl -n kube-system rollout status deployment/traefik --timeout=180s

stop: ## Para el clúster sin borrarlo (libera memoria en WSL)
> k3d cluster stop $(CLUSTER)

start: ## Arranca el clúster parado
> k3d cluster start $(CLUSTER)

destroy: ## Borra el clúster
> k3d cluster delete $(CLUSTER)
