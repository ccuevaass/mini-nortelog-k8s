# RB-01: Despliegue desde cero

| Campo | Valor |
|---|---|
| Sistema | mini-nortelog-k8s (clúster k3d `mini-nortelog`) |
| Cuándo usarlo | Primera instalación en un equipo, después de un `make destroy` o cuando el clúster ha quedado en mal estado y se quiere empezar de nuevo |
| Tiempo estimado | Unos 6 minutos (5 minutos y 36 segundos medidos en la prueba 7) |
| Resultado esperado | Las tres URLs responden en el navegador de Windows |
| Última revisión | 17/12/2026 |

## 1. Requisitos previos

En Windows:

- Docker Desktop abierto, con «Engine running», y la integración de WSL activada para Ubuntu (Settings → Resources → WSL integration).

En la terminal de Ubuntu (WSL2), comprobar que están las herramientas:

```bash
docker version --format '{{.Server.Version}}' && k3d version && kubectl version --client && make --version | head -1
```

Versiones probadas: Docker 29.8.0, k3d v5.9.0, kubectl v1.35.5 y make 4.4.1.

Comprobar también que no hay otro programa usando el puerto 8080:

```bash
ss -ltn | grep ':8080' || echo "Puerto 8080 libre"
```

## 2. Preparar el repositorio y las credenciales

Si no está clonado:

```bash
git clone https://github.com/ccuevaass/mini-nortelog-k8s.git && cd mini-nortelog-k8s
```

Crear el `.env` a partir de la plantilla:

```bash
cp .env.example .env
```

El `.env` está en el `.gitignore` y no se sube nunca a Git. Para un uso real, cambiar `POSTGRES_PASSWORD` por una contraseña propia antes de seguir.

## 3. Borrar el clúster anterior (si existe)

```bash
make destroy
```

Si no había clúster, k3d avisa de que no lo encuentra y se puede seguir.

## 4. Levantar todo

```bash
make cluster secret deploy test
```

Si Docker Hub está limitando las descargas, o si se han creado varios clústeres seguidos, usar esta otra versión, que mete en los nodos las imágenes del Docker local:

```bash
make cluster images secret deploy test
```

Qué hace cada paso:

| Paso | Qué hace | Qué debe salir |
|---|---|---|
| `cluster` | Crea 1 server, 2 agents y el loadbalancer, y espera a nodos y Traefik | `node/... condition met` en los 3 nodos y `deployment "traefik" successfully rolled out` |
| `images` | Descarga las imágenes y las importa en los nodos | `Successfully imported` y ninguna línea ERRO |
| `secret` | Crea el namespace y el Secret de PostgreSQL desde el `.env` | `secret/postgres-credenciales created` |
| `deploy` | Aplica todos los manifiestos y espera a que estén listos | `condition met` en adminer, envios, postgres y web |
| `test` | Pide las tres URLs | Tres líneas con `200` y `Las 3 URLs responden correctamente` |

## 5. Comprobaciones

Nodos y Pods:

```bash
kubectl get nodes && kubectl get pods -n mini-nortelog -o wide
```

Deben salir los 3 nodos en Ready y 7 Pods en Running: 2 de web, 3 de envios, 1 de postgres y 1 de adminer.

Base de datos:

```bash
kubectl -n mini-nortelog exec deploy/postgres -- pg_isready
```

Debe responder `accepting connections`.

Desde el navegador de Windows:

- http://web.nortelog.localhost:8080 enseña la página de NorteLog.
- http://envios.nortelog.localhost:8080 responde con el `Hostname` del Pod, que cambia al recargar.
- http://adminer.nortelog.localhost:8080 muestra el acceso de Adminer. Elegir PostgreSQL como sistema; el servidor `postgres` ya viene relleno, y el usuario, la contraseña y la base de datos son los del `.env`.

## 6. Problemas frecuentes

| Síntoma | Causa | Solución |
|---|---|---|
| `make deploy` termina con `timed out waiting for the condition` en todos los Deployments | Los nodos no consiguen descargar las imágenes a tiempo (descargas lentas o límite de Docker Hub) | `make images && make deploy` |
| Algún Pod en `ErrImagePull` o `ImagePullBackOff` | Mismo motivo | `make images` y esperar a que Kubernetes vuelva a intentarlo, o `make deploy` |
| `curl: (52) Empty reply from server` justo después de crear el clúster | Traefik todavía se está instalando | Esperar a que termine `kubectl -n kube-system rollout status deployment/traefik`. `make cluster` ya lo espera solo |
| `make secret` dice `Falta el fichero .env` | No se ha copiado la plantilla | `cp .env.example .env` |
| `make cluster` falla porque el puerto 8080 está ocupado | Otro programa usa el 8080 | Cerrar ese programa y repetir |
| `make cluster` dice que el clúster ya existe | Quedó uno anterior | `make destroy` y repetir |
| `make images` muestra `content digest ... not found` | Versión antigua del Makefile, que exportaba las imágenes de todas las arquitecturas | Usar el Makefile actual, que exporta solo `linux/amd64` |
| Adminer da error al entrar | Sistema elegido MySQL, que es el que sale por defecto | Elegir PostgreSQL en el desplegable |

## 7. Al terminar

Para liberar memoria sin perder nada:

```bash
make stop
```

Y para volver a usarlo:

```bash
make start
```

Para borrarlo todo (se pierden los datos de PostgreSQL):

```bash
make destroy
```
