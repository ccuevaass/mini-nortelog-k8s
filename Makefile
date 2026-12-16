# Makefile de mini-nortelog-k8s
# Arranque completo: cp .env.example .env && make cluster secret deploy test

# Las órdenes empiezan por ">" en vez de tabulador
.RECIPEPREFIX = >
.DEFAULT_GOAL := help

CLUSTER   := mini-nortelog
CONFIG    := k3d/cluster.yaml
NAMESPACE := mini-nortelog
SECRET    := postgres-credenciales
IMAGES    := nginx:1.27.4-alpine traefik/whoami:v1.10.3 postgres:16.6-alpine adminer:4.8.1
HOSTS     := web envios adminer

.PHONY: help cluster secret deploy test images stop start destroy

help: ## Muestra los objetivos disponibles
> @grep -E '^[a-z-]+:.*## ' Makefile | awk 'BEGIN {FS = ":.*## "} {printf "  %-10s %s\n", $$1, $$2}'

cluster: ## Crea el clúster desde k3d/cluster.yaml
> k3d cluster create --config $(CONFIG)
> kubectl wait --for=condition=Ready nodes --all --timeout=120s
> until kubectl -n kube-system get deployment traefik >/dev/null 2>&1; do sleep 3; done
> kubectl -n kube-system rollout status deployment/traefik --timeout=180s

secret: ## Crea el Secret de PostgreSQL a partir del .env
> @test -f .env || (echo "Falta el fichero .env: ejecuta cp .env.example .env" && exit 1)
> kubectl apply -f k8s/namespace.yaml
> kubectl -n $(NAMESPACE) create secret generic $(SECRET) --from-env-file=.env --dry-run=client -o yaml | kubectl label --local -f - -o yaml app=postgres part-of=mini-nortelog | kubectl apply -f -

deploy: ## Despliega todos los manifiestos y espera a que estén listos
> kubectl apply -k k8s
> kubectl -n $(NAMESPACE) wait --for=condition=Available deployment --all --timeout=180s

test: ## Comprueba que las 3 URLs responden
> @for h in $(HOSTS); do code=$$(curl -s -o /dev/null -w '%{http_code}' --fail --retry 10 --retry-delay 2 --retry-all-errors -H "Host: $$h.nortelog.localhost" http://localhost:8080); echo "http://$$h.nortelog.localhost:8080 -> $$code"; [ "$$code" = "200" ] || exit 1; done
> @echo "Las 3 URLs responden correctamente"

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
