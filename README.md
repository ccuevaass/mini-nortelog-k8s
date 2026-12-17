# mini-nortelog-k8s

[![CI](https://github.com/ccuevaass/mini-nortelog-k8s/actions/workflows/ci.yml/badge.svg)](https://github.com/ccuevaass/mini-nortelog-k8s/actions/workflows/ci.yml)

Despliegue de una versión reducida de los servicios de NorteLog, una empresa de logística ficticia, en un clúster local de Kubernetes creado con k3d. Todo el entorno está definido como código y se levanta con un solo comando.

> A small Kubernetes lab that deploys the services of NorteLog, a fictional logistics company, on a local k3d cluster.
> It runs a web page, a shipment tracking service, PostgreSQL and Adminer behind Traefik, all defined as code.
> The whole environment can be rebuilt with one command, and a GitHub Actions pipeline deploys it on a clean cluster on every push.

## Arquitectura

### Exterior: Windows, WSL y los contenedores de k3d

```mermaid
flowchart LR
    subgraph win["Windows"]
        nav["Navegador<br/>*.nortelog.localhost:8080"]
    end
    subgraph wsl["WSL2 con Ubuntu"]
        subgraph docker["Docker"]
            lb["k3d-mini-nortelog-serverlb<br/>puerto 8080 → 80"]
            s0["k3d-mini-nortelog-server-0<br/>plano de control"]
            a0["k3d-mini-nortelog-agent-0"]
            a1["k3d-mini-nortelog-agent-1"]
        end
    end
    nav -->|"localhost:8080"| lb
    lb --> s0
    lb --> a0
    lb --> a1
```

k3d conecta el puerto 8080 de WSL con el puerto 80 del loadbalancer del clúster, WSL lo reenvía a Windows, y el navegador resuelve cualquier nombre terminado en `.localhost` a mi propio equipo. Cada nodo de Kubernetes es un contenedor de Docker.

### Interior del clúster

```mermaid
flowchart TB
    subgraph ns["namespace mini-nortelog"]
        ing["Ingress nortelog<br/>clase traefik"]
        svcweb["Service web :80"]
        svcenv["Service envios :80"]
        svcadm["Service adminer :8080"]
        svcpg["Service postgres :5432"]
        depweb["Deployment web<br/>2 Pods nginx"]
        depenv["Deployment envios<br/>3 Pods whoami"]
        depadm["Deployment adminer<br/>1 Pod"]
        deppg["Deployment postgres<br/>1 Pod"]
        cm[("ConfigMap web-html<br/>index.html")]
        sec[("Secret postgres-credenciales<br/>creado desde .env")]
        pvc[("PVC postgres-datos<br/>1 GiB local-path")]

        ing -->|"web.nortelog.localhost"| svcweb
        ing -->|"envios.nortelog.localhost"| svcenv
        ing -->|"adminer.nortelog.localhost"| svcadm
        svcweb --> depweb
        svcenv --> depenv
        svcadm --> depadm
        depadm -->|"postgres:5432"| svcpg
        svcpg --> deppg
        cm -.-> depweb
        sec -.-> deppg
        pvc -.-> deppg
    end
```

Traefik, el controlador de Ingress que trae K3s, recibe todas las peticiones y las manda a cada Service según el nombre de host. Adminer se conecta a PostgreSQL por el nombre del Service (`postgres`), no por IP.

## Tecnologías

| Herramienta | Para qué se usa |
|---|---|
| WSL2 con Ubuntu | Entorno Linux dentro de Windows donde se ejecuta todo |
| Docker | Ejecuta los contenedores que hacen de nodos del clúster |
| k3d | Crea el clúster de K3s dentro de Docker a partir de `k3d/cluster.yaml` |
| K3s v1.35.5 | Distribución ligera de Kubernetes (1 server y 2 agents) |
| kubectl | Gestiona el clúster y aplica los manifiestos |
| Kustomize | Agrupa todos los manifiestos para aplicarlos con `kubectl apply -k` |
| Traefik | Controlador de Ingress que viene con K3s; reparte el tráfico por nombre de host |
| local-path | StorageClass de K3s que da el disco de PostgreSQL |
| nginx 1.27.4 | Sirve la web corporativa desde un ConfigMap |
| traefik/whoami v1.10.3 | Simula el seguimiento de envíos; responde con el nombre del Pod |
| PostgreSQL 16.6 | Base de datos con datos persistentes |
| Adminer 4.8.1 | Administración de la base de datos desde el navegador |
| Make | Automatiza todo el ciclo de vida del entorno |
| GitHub Actions | Pipeline que valida y despliega en un clúster k3d limpio |
| yamllint, kubeconform y gitleaks | Revisan los YAML, validan los manifiestos y buscan secretos en el historial |

## Requisitos previos

Probado en Windows con WSL2 y Ubuntu, usando Docker Desktop con la integración de WSL activada para Ubuntu.

| Herramienta | Versión probada |
|---|---|
| Docker | 29.8.0 |
| k3d | v5.9.0 |
| kubectl | v1.35.5 |
| GNU Make | 4.4.1 |
| git | 2.53.0 |

Con todo desplegado, el clúster usa unos 1,2 GB de memoria (el server unos 620 MB y cada agent unos 250-280 MB). Conviene que WSL tenga al menos 4 GB disponibles.

## Cómo levantarlo

En la terminal de Ubuntu:

```bash
git clone https://github.com/ccuevaass/mini-nortelog-k8s.git
cd mini-nortelog-k8s
cp .env.example .env
make cluster secret deploy test
```

El último comando crea el clúster, crea el Secret de PostgreSQL a partir del `.env`, despliega todo, espera a que esté listo y comprueba que las tres URLs responden. Tarda unos 5 minutos y medio, casi todo en descargar las imágenes.

Si Docker Hub limita las descargas (sin cuenta solo permite unas pocas por hora), se puede añadir `images` para meter en los nodos las imágenes del Docker local:

```bash
make cluster images secret deploy test
```

Después, desde el navegador de Windows:

- Web: http://web.nortelog.localhost:8080
- Envíos: http://envios.nortelog.localhost:8080
- Adminer: http://adminer.nortelog.localhost:8080 (servidor `postgres`, con el usuario, la contraseña y la base de datos del `.env`)

Todos los objetivos del Makefile:

| Objetivo | Qué hace |
|---|---|
| `make cluster` | Crea el clúster desde `k3d/cluster.yaml` y espera a nodos y Traefik |
| `make secret` | Crea el Secret de PostgreSQL a partir del `.env` |
| `make deploy` | Despliega todo con `kubectl apply -k` y espera a que esté listo |
| `make test` | Comprueba que las tres URLs responden con 200 |
| `make images` | Descarga las imágenes y las importa al clúster con `k3d image import` |
| `make stop` / `make start` | Paran y arrancan el clúster sin borrarlo |
| `make destroy` | Borra el clúster |

El procedimiento completo, con comprobaciones y problemas frecuentes, está en el runbook [RB-01](runbooks/RB-01-despliegue-desde-cero.md).

## Estructura del repositorio

```
mini-nortelog-k8s/
├── README.md
├── LICENSE                     # MIT
├── .gitignore                  # .env y kubeconfig
├── .env.example                # valores de ejemplo de PostgreSQL
├── .yamllint.yml               # reglas de yamllint
├── Makefile
├── k3d/
│   └── cluster.yaml            # definición del clúster
├── k8s/
│   ├── kustomization.yaml
│   ├── namespace.yaml
│   ├── web/                    # configmap, deployment y service
│   ├── envios/                 # deployment y service
│   ├── postgres/               # pvc, deployment y service (el Secret no)
│   ├── adminer/                # deployment y service
│   └── ingress.yaml
├── docs/
│   ├── pruebas.md
│   └── adr/
│       └── 001-k3d.md
├── runbooks/
│   └── RB-01-despliegue-desde-cero.md
└── .github/workflows/
    └── ci.yml
```

## Pruebas realizadas

El detalle, con los comandos y las salidas, está en [docs/pruebas.md](docs/pruebas.md).

| Prueba | Resultado |
|---|---|
| 1. Autorreparación | Al borrar un Pod de la web, el Deployment crea otro en 1 segundo |
| 2. Reparto de carga | 9 peticiones a Envíos se reparten entre los 3 Pods, 3 para cada uno |
| 3. Escalado | Envíos pasa de 3 a 5 réplicas en 8 segundos y baja a 2; `make deploy` lo devuelve a 3 |
| 4. Actualización y vuelta atrás | Cambio de whoami v1.10.3 a v1.11.0 Pod a Pod, sin parar todas las copias a la vez, y `rollout undo` a la anterior |
| 5. Caída de un nodo | Las webs con varias réplicas vuelven en 1 minuto; lo que tiene una sola réplica tarda unos 5 minutos y medio; si cae Traefik, se cortan las tres webs hasta que se recrea; PostgreSQL no vuelve hasta que vuelve el nodo |
| 6. Persistencia | Los datos sobreviven a borrar el Pod y a `make stop`/`make start`, pero no a `make destroy`, porque local-path los guarda dentro del contenedor del nodo |
| 7. Reconstrucción total | De clúster borrado a las tres URLs funcionando en 5 minutos y 36 segundos |

## Limitaciones

Este proyecto es un laboratorio, no un entorno de producción:

- k3d mete todos los nodos en el mismo equipo. Si se apaga el portátil se cae todo, así que no hay alta disponibilidad real.
- Solo hay un server (plano de control). Si cae, no se puede gestionar el clúster.
- local-path guarda los datos en una carpeta dentro del nodo. El volumen queda atado a ese nodo y, si se borra el clúster, se pierden. En producción haría falta un almacenamiento de red y copias de seguridad.
- PostgreSQL tiene una sola réplica y no hay copias de seguridad automáticas.
- Traefik y Adminer tienen una sola réplica. En la prueba 5 se ve que, si cae el nodo donde está Traefik, se cortan todas las webs durante unos minutos.
- No hay HTTPS: el acceso es por HTTP, por `localhost` y por el puerto 8080.
- Las credenciales van en un Secret de Kubernetes, que solo está codificado en base64, no cifrado. En producción usaría algo como Sealed Secrets o un gestor de secretos externo.
- Los nodos descargan las imágenes de Docker Hub, que limita las descargas sin cuenta. Por eso existe `make images`.

## Lo que he aprendido

Lo que más me ha costado entender ha sido la persistencia: hasta que no busqué dónde guardaba local-path los datos, no tenía claro por qué sobrevivían a un `make stop` y no a un `make destroy`. También he visto que tener varias réplicas no sirve de mucho si hay una pieza única por la que pasa todo, como Traefik, y que Kubernetes tarda unos 5 minutos en dar por perdido un nodo. Al recrear el clúster varias veces seguidas me encontré con que los Pods no arrancaban, y ahí entendí para qué servía `make images`. Trabajar con ramas, Pull Requests, releases y una pipeline que tiene que estar en verde para poder fusionar me ha servido para ver cómo se organiza un proyecto en una empresa.

Si lo volviera a hacer, pondría Traefik con dos réplicas, usaría un StatefulSet con copias de seguridad para PostgreSQL y, en vez de lanzar los comandos a mano, guardaría la salida de cada prueba en un fichero de log para documentarlas.

## Autor y licencia

Alejandro Cuevas Santiago, estudiante de 2º de ASIR ([ccuevaass](https://github.com/ccuevaass) en GitHub).

Publicado con licencia MIT (ver [LICENSE](LICENSE)).

Es un proyecto formativo: NorteLog es una empresa ficticia y todos los datos que aparecen son de ejemplo.
