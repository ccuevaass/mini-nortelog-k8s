# Makefile de mini-nortelog-k8s
# Arranque completo: cp .env.example .env && make cluster secret deploy test

# Las órdenes empiezan por ">" en vez de tabulador
.RECIPEPREFIX = >
.DEFAULT_GOAL := help

CLUSTER   := mini-nortelog
CONFIG    := k3d/cluster.yaml
NAMESPACE := mini-nortelog
IMAGES    := nginx:1.27.4-alpine traefik/whoami:v1.10.3

.PHONY: help cluster deploy images stop start destroy

help: ## Muestra los objetivos disponibles
> @grep -E '^[a-z-]+:.*## ' Makefile | awk 'BEGIN {FS = ":.*## "} {printf "  %-10s %s\n", $$1, $$2}'

cluster: ## Crea el clúster desde k3d/cluster.yaml
> k3d cluster create --config $(CONFIG)
> kubectl wait --for=condition=Ready nodes --all --timeout=120s
> until kubectl -n kube-system get deployment traefik >/dev/null 2>&1; do sleep 3; done
> kubectl -n kube-system rollout status deployment/traefik --timeout=180s

deploy: ## Despliega todos los manifiestos y espera a que estén listos
> kubectl apply -k k8s
> kubectl -n $(NAMESPACE) wait --for=condition=Available deployment --all --timeout=180s

images: ## Descarga las imágenes y las importa al clúster
> for img in $(IMAGES); do docker pull --platform linux/amd64 $$img; done
> docker save --platform linux/amd64 -o /tmp/mini-nortelog-images.tar $(IMAGES)
> k3d image import /tmp/mini-nortelog-images.tar -c $(CLUSTER)
> rm -f /tmp/mini-nortelog-images.tar

stop: ## Para el clúster sin borrarlo (libera memoria en WSL)
> k3d cluster stop $(CLUSTER)

start: ## Arranca el clúster parado
> k3d cluster start $(CLUSTER)

destroy: ## Borra el clúster
> k3d cluster delete $(CLUSTER)
