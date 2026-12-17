# Pruebas realizadas

Todas las pruebas se han hecho en mi portátil, con Windows, WSL2 con Ubuntu y Docker Desktop, sobre el clúster que se crea con `make cluster`. Los comandos se lanzan desde la carpeta del repositorio, en la terminal de Ubuntu.

Antes de empezar, este es el estado del clúster y la memoria que usa:

```
$ docker stats --no-stream --format "table {{.Name}}\t{{.MemUsage}}" | grep -E "NAME|k3d"
NAME                          MEM USAGE / LIMIT
k3d-mini-nortelog-tools       3.172MiB / 15.27GiB
k3d-mini-nortelog-serverlb    41.34MiB / 15.27GiB
k3d-mini-nortelog-agent-1     244.2MiB / 15.27GiB
k3d-mini-nortelog-agent-0     279.1MiB / 15.27GiB
k3d-mini-nortelog-server-0    617.1MiB / 15.27GiB
```

Entre los cinco contenedores el clúster ocupa unos 1,2 GB de memoria.

## Índice

1. [Autorreparación](#1-autorreparación)
2. [Reparto de carga](#2-reparto-de-carga)
3. [Escalado](#3-escalado)
4. [Actualización y vuelta atrás](#4-actualización-y-vuelta-atrás)
5. [Caída de un nodo](#5-caída-de-un-nodo)
6. [Persistencia en tres niveles](#6-persistencia-en-tres-niveles)
7. [Reconstrucción total](#7-reconstrucción-total)

---

## 1. Autorreparación

Objetivo: borrar un Pod de la web y comprobar que el Deployment crea otro.

```
$ kubectl get pods -n mini-nortelog -l app=web
NAME                   READY   STATUS    RESTARTS      AGE
web-58bcfd4747-nxlmd   1/1     Running   1 (36m ago)   16h
web-58bcfd4747-zd4fz   1/1     Running   0             14h

$ kubectl delete pod -n mini-nortelog $(kubectl get pods -n mini-nortelog -l app=web -o jsonpath='{.items[0].metadata.name}') && kubectl get pods -n mini-nortelog -l app=web
pod "web-58bcfd4747-nxlmd" deleted from mini-nortelog namespace
NAME                   READY   STATUS              RESTARTS   AGE
web-58bcfd4747-2zmzw   0/1     ContainerCreating   0          1s
web-58bcfd4747-zd4fz   1/1     Running             0          14h
```

Resultado: en cuanto borro `web-58bcfd4747-nxlmd`, aparece `web-58bcfd4747-2zmzw` con 1 segundo de vida. El Deployment pide 2 réplicas y, al ver que solo queda una, crea otra para volver a tener 2. Mientras tanto la otra copia sigue atendiendo, así que la web no deja de funcionar.

---

## 2. Reparto de carga

Objetivo: comprobar que varias peticiones a Envíos las atienden Pods distintos.

Hago 9 peticiones a través del Ingress, igual que haría el navegador, y me quedo con la línea `Hostname`, que es el nombre del Pod que contesta:

```
$ for i in $(seq 1 9); do curl -s -H "Host: envios.nortelog.localhost" http://localhost:8080 | grep Hostname; done
Hostname: envios-54fb5c78f6-pxfb4
Hostname: envios-54fb5c78f6-xw7nt
Hostname: envios-54fb5c78f6-2pnqr
Hostname: envios-54fb5c78f6-xw7nt
Hostname: envios-54fb5c78f6-2pnqr
Hostname: envios-54fb5c78f6-pxfb4
Hostname: envios-54fb5c78f6-2pnqr
Hostname: envios-54fb5c78f6-pxfb4
Hostname: envios-54fb5c78f6-xw7nt
```

Resultado: las 9 peticiones se reparten entre los 3 Pods, 3 para cada uno. Traefik recibe la petición y la manda cada vez a una de las réplicas que tiene el Service. Desde el navegador pasa lo mismo: al recargar `http://envios.nortelog.localhost:8080` cambia el `Hostname`.

---

## 3. Escalado

Objetivo: pasar Envíos de 3 a 5 réplicas y luego bajarlo a 2.

Subida a 5:

```
$ kubectl scale deployment envios -n mini-nortelog --replicas=5 && kubectl rollout status deployment/envios -n mini-nortelog && kubectl get pods -n mini-nortelog -l app=envios -o wide
deployment.apps/envios scaled
Waiting for deployment "envios" rollout to finish: 3 of 5 updated replicas are available...
Waiting for deployment "envios" rollout to finish: 4 of 5 updated replicas are available...
deployment "envios" successfully rolled out
NAME                      READY   STATUS    RESTARTS      AGE   IP           NODE
envios-54fb5c78f6-2pnqr   1/1     Running   1 (38m ago)   16h   10.42.2.10   k3d-mini-nortelog-agent-0
envios-54fb5c78f6-pxfb4   1/1     Running   1 (38m ago)   16h   10.42.0.12   k3d-mini-nortelog-agent-1
envios-54fb5c78f6-vjq6f   1/1     Running   0             8s    10.42.1.9    k3d-mini-nortelog-server-0
envios-54fb5c78f6-xkxxj   1/1     Running   0             8s    10.42.1.10   k3d-mini-nortelog-server-0
envios-54fb5c78f6-xw7nt   1/1     Running   0             14h   10.42.2.9    k3d-mini-nortelog-agent-0
```

Bajada a 2:

```
$ kubectl scale deployment envios -n mini-nortelog --replicas=2 && kubectl get pods -n mini-nortelog -l app=envios && sleep 15 && kubectl get pods -n mini-nortelog -l app=envios
deployment.apps/envios scaled
NAME                      READY   STATUS        RESTARTS      AGE
envios-54fb5c78f6-2pnqr   1/1     Running       1 (38m ago)   16h
envios-54fb5c78f6-pxfb4   1/1     Running       1 (38m ago)   16h
envios-54fb5c78f6-vjq6f   1/1     Terminating   0             16s
envios-54fb5c78f6-xkxxj   1/1     Terminating   0             16s
envios-54fb5c78f6-xw7nt   1/1     Terminating   0             14h
NAME                      READY   STATUS    RESTARTS      AGE
envios-54fb5c78f6-2pnqr   1/1     Running   1 (38m ago)   16h
envios-54fb5c78f6-pxfb4   1/1     Running   1 (38m ago)   16h
```

Vuelta al estado que hay en Git:

```
$ make deploy && kubectl get pods -n mini-nortelog -l app=envios
...
deployment.apps/envios configured
...
NAME                      READY   STATUS    RESTARTS      AGE
envios-54fb5c78f6-2pnqr   1/1     Running   1 (38m ago)   16h
envios-54fb5c78f6-jdh57   1/1     Running   0             8s
envios-54fb5c78f6-pxfb4   1/1     Running   1 (38m ago)   16h
```

Resultado: al subir a 5 se crean dos Pods nuevos en 8 segundos, y Kubernetes los coloca en server-0, el nodo que tenía menos carga de Envíos. Al bajar a 2, se borran 3 Pods (salen un momento en Terminating) y quedan los 2 más antiguos.

`kubectl scale` es un cambio manual que no queda guardado en ningún sitio. En cuanto lanzo `make deploy`, Kubernetes vuelve a aplicar lo que dice el YAML del repositorio (3 réplicas) y crea uno nuevo. Por eso en este proyecto los cambios de verdad se hacen en el fichero y no con comandos sueltos.

---

## 4. Actualización y vuelta atrás

Objetivo: cambiar la versión de Envíos, seguir el despliegue y volver a la versión anterior.

```
$ kubectl get deployment envios -n mini-nortelog -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
traefik/whoami:v1.10.3

$ kubectl set image deployment/envios whoami=traefik/whoami:v1.11.0 -n mini-nortelog && kubectl rollout status deployment/envios -n mini-nortelog
deployment.apps/envios image updated
Waiting for deployment "envios" rollout to finish: 0 out of 3 new replicas have been updated...
Waiting for deployment "envios" rollout to finish: 1 out of 3 new replicas have been updated...
Waiting for deployment "envios" rollout to finish: 2 out of 3 new replicas have been updated...
Waiting for deployment "envios" rollout to finish: 1 old replicas are pending termination...
deployment "envios" successfully rolled out

$ kubectl get deployment envios -n mini-nortelog -o jsonpath='{.spec.template.spec.containers[0].image}'; echo; kubectl rollout history deployment/envios -n mini-nortelog
traefik/whoami:v1.11.0
deployment.apps/envios
REVISION  CHANGE-CAUSE
1         <none>
2         <none>

$ kubectl rollout undo deployment/envios -n mini-nortelog && kubectl rollout status deployment/envios -n mini-nortelog && kubectl get deployment envios -n mini-nortelog -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
deployment.apps/envios rolled back
Waiting for deployment "envios" rollout to finish: 0 out of 3 new replicas have been updated...
Waiting for deployment "envios" rollout to finish: 1 out of 3 new replicas have been updated...
Waiting for deployment "envios" rollout to finish: 2 out of 3 new replicas have been updated...
Waiting for deployment "envios" rollout to finish: 1 old replicas are pending termination...
deployment "envios" successfully rolled out
traefik/whoami:v1.10.3
```

(He quitado las líneas repetidas de `rollout status`; en la terminal cada mensaje sale varias veces.)

Resultado: la actualización se hace poco a poco. Kubernetes arranca un Pod con la versión nueva, espera a que pase la readinessProbe y entonces quita uno viejo, y así hasta cambiar los 3. Kubernetes nunca para todas las copias a la vez, así que siempre queda alguna atendiendo peticiones mientras se actualiza. El historial guarda cada versión como una revisión, y `rollout undo` vuelve a la anterior siguiendo el mismo proceso, hasta tener otra vez `v1.10.3`.

---

## 5. Caída de un nodo

Objetivo: parar el nodo `k3d-mini-nortelog-agent-1` con `k3d node stop`, ver qué sigue respondiendo, qué se recupera solo y cuánto tarda, y volver a arrancarlo.

Para ver la evolución uso siempre el mismo comando de «foto», que enseña la hora, los nodos, en qué nodo está cada Pod (incluido Traefik) y el código HTTP de cada URL. Un `000` significa que no ha habido respuesta en 3 segundos.

```
date +%T && kubectl get nodes --no-headers && kubectl get pods -A -o wide --no-headers | grep -E "mini-nortelog|traefik" && for h in web envios adminer; do echo "$h -> $(curl -s -o /dev/null -m 3 -w '%{http_code}' -H "Host: $h.nortelog.localhost" http://localhost:8080)"; done
```

La hice tres veces. Cada vez Kubernetes había colocado los Pods en nodos distintos, y eso cambió bastante el resultado, así que explico los tres intentos.

### Intento 1: todo se corta y no sé por qué

En el primer intento paré el nodo a las 09:21:15. A las 09:26:05 agent-1 ya salía NotReady y las tres URLs daban `000`, aunque web y adminer tenían Pods en nodos sanos y postgres seguía aceptando conexiones en agent-0:

```
09:26:05
k3d-mini-nortelog-agent-0    Ready      <none>          16h   v1.35.5+k3s1
k3d-mini-nortelog-agent-1    NotReady   <none>          16h   v1.35.5+k3s1
k3d-mini-nortelog-server-0   Ready      control-plane   16h   v1.35.5+k3s1
...
web -> 000
envios -> 000
adminer -> 000
$ kubectl -n mini-nortelog exec deploy/postgres -- pg_isready
/var/run/postgresql:5432 - accepting connections
```

En esa foto no estaba mirando dónde estaba Traefik, así que no podía explicar el resultado. Por eso repetí la prueba añadiendo Traefik a la foto. Con el intento 3 quedó claro: es lo que pasa cuando Traefik está en el nodo que se cae.

### Intento 2: Traefik en un nodo que sigue vivo

Antes de parar el nodo, Traefik estaba en agent-0. En agent-1 estaban postgres, adminer, una copia de web y una de envíos. En este intento no guardé la hora exacta de la parada; los tiempos los calculo a partir de la primera foto, que hice unos 30 segundos después de parar el nodo.

| Hora | Tiempo desde la caída | Estado de agent-1 | web | envíos | adminer |
|---|---|---|---|---|---|
| 09:52:46 | unos 30 s | Ready | 000 | 000 | 503 |
| 09:54:00 | unos 1 min 45 s | NotReady | 200 | 200 | 503 |
| 09:59:32 | unos 7 min 15 s | NotReady | 200 | 200 | 200 |

Foto de las 09:59:32 (solo las líneas de la aplicación):

```
mini-nortelog   adminer-598846d779-vh455   1/1   Running       0   103s   k3d-mini-nortelog-server-0
mini-nortelog   adminer-598846d779-vkv94   1/1   Terminating   0   17m    k3d-mini-nortelog-agent-1
mini-nortelog   envios-54fb5c78f6-2lzcc    1/1   Terminating   0   17m    k3d-mini-nortelog-agent-1
mini-nortelog   envios-54fb5c78f6-zt2sz    1/1   Running       0   103s   k3d-mini-nortelog-server-0
mini-nortelog   postgres-64c5bf8948-5rs4l  0/1   Pending       0   103s   <none>
mini-nortelog   postgres-64c5bf8948-hq9bj  1/1   Terminating   0   17m    k3d-mini-nortelog-agent-1
mini-nortelog   web-58bcfd4747-94l82       1/1   Running       0   103s   k3d-mini-nortelog-agent-0
mini-nortelog   web-58bcfd4747-pjj5l       1/1   Terminating   0   17m    k3d-mini-nortelog-agent-1
```

Lo que pasa en cada momento:

- Justo después de la caída, Kubernetes todavía no se ha enterado: el nodo sale Ready y sigue mandando peticiones a los Pods de agent-1, que ya no contestan. Web y envíos dan `000` y adminer da `503` (Traefik no tiene ninguna copia sana de adminer a la que mandar la petición).
- Hacia el minuto, el nodo pasa a NotReady. Kubernetes deja de mandar tráfico a los Pods de ese nodo y web y envíos vuelven a responder con las copias que tienen en otros nodos. Adminer sigue sin servicio porque solo tiene una réplica y estaba en el nodo caído. Los Pods de agent-1 siguen saliendo como Running solo porque el nodo no puede avisar de que han caído.
- A los 5 minutos y medio, más o menos, Kubernetes da por perdidos los Pods de agent-1 (pasan a Terminating) y crea otros en los nodos que quedan. Adminer vuelve. Postgres, en cambio, se queda en Pending sin nodo: su disco de local-path está dentro de agent-1 y no se puede mover a otro nodo (lo explico en la prueba 6). La base de datos no vuelve hasta que vuelve el nodo.

Al arrancar otra vez agent-1, ese Pod de postgres que estaba en Pending (`postgres-64c5bf8948-5rs4l`) se colocó en agent-1 y arrancó con sus datos. Se ve al principio de la prueba 6, que hice justo después.

### Intento 3: Traefik en el nodo que se cae

Esta vez Traefik estaba en agent-1, el nodo que paré. Postgres estaba en server-0.

```
12:21:02
...
kube-system     traefik-9bcdbbd9-qtff4     1/1   Running   1 (13m ago)   132m   k3d-mini-nortelog-agent-1
mini-nortelog   postgres-64c5bf8948-p8ntw  1/1   Running   0             71m    k3d-mini-nortelog-server-0
...
web -> 200
envios -> 200
adminer -> 200
--- PARO EL NODO ---
12:21:02
```

| Hora | Tiempo desde la caída | Estado de agent-1 | web | envíos | adminer |
|---|---|---|---|---|---|
| 12:21:02 | antes de pararlo | Ready | 200 | 200 | 200 |
| 12:21:34 | 32 s | Ready | 000 | 000 | 000 |
| 12:25:21 | 4 min 19 s | NotReady | 000 | 000 | 000 |
| 12:29:02 | 8 min | NotReady | 200 | 200 | 200 |

Foto de las 12:29:02 (líneas de Traefik):

```
kube-system   traefik-9bcdbbd9-qtff4   1/1   Terminating   1 (21m ago)   140m    k3d-mini-nortelog-agent-1
kube-system   traefik-9bcdbbd9-rvlcb   1/1   Running       0             2m10s   k3d-mini-nortelog-server-0
```

Aquí se cae todo a la vez, y no vuelve cuando el nodo pasa a NotReady, porque lo que se ha caído es Traefik, la puerta de entrada de las tres webs. Aunque web, envíos y adminer tengan copias sanas en otros nodos, no llega ninguna petición. Kubernetes recrea Traefik en server-0 unos 5 minutos y 50 segundos después de la caída (12:26:52 aproximadamente, según los 2m10s de edad), y a partir de ahí las tres webs vuelven a dar `200`. Postgres no se entera, porque estaba en otro nodo.

El intento 1 se comportó exactamente igual, así que lo más probable es que entonces Traefik también estuviera en agent-1.

### Después de arrancar el nodo

El nodo se arranca con `k3d node start`. En el intento 1 tardó menos de un minuto en volver a estar listo:

```
$ date +%T && k3d node start k3d-mini-nortelog-agent-1 && kubectl wait --for=condition=Ready node/k3d-mini-nortelog-agent-1 --timeout=120s && sleep 30
09:27:04
INFO[0000] Starting node 'k3d-mini-nortelog-agent-1'
node/k3d-mini-nortelog-agent-1 condition met
```

Esta es la foto con el nodo ya de vuelta, después del intento 3 (la hice más tarde, con el clúster arrancado de nuevo):

```
21:58:17
k3d-mini-nortelog-agent-0    Ready   <none>          11h   v1.35.5+k3s1
k3d-mini-nortelog-agent-1    Ready   <none>          11h   v1.35.5+k3s1
k3d-mini-nortelog-server-0   Ready   control-plane   11h   v1.35.5+k3s1
kube-system     svclb-traefik-f15c8b0c-pwx4h   2/2   Running   ...   k3d-mini-nortelog-agent-1
kube-system     traefik-9bcdbbd9-n7wt5         1/1   Running   ...   k3d-mini-nortelog-agent-0
mini-nortelog   adminer-598846d779-htnrx       1/1   Running   ...   k3d-mini-nortelog-agent-0
mini-nortelog   envios-54fb5c78f6-9ls9n        1/1   Running   ...   k3d-mini-nortelog-agent-0
mini-nortelog   envios-54fb5c78f6-gvllj        1/1   Running   ...   k3d-mini-nortelog-agent-0
mini-nortelog   envios-54fb5c78f6-kw557        1/1   Running   ...   k3d-mini-nortelog-agent-0
mini-nortelog   postgres-64c5bf8948-t7bwz      1/1   Running   ...   k3d-mini-nortelog-server-0
mini-nortelog   web-58bcfd4747-b77wm           1/1   Running   ...   k3d-mini-nortelog-agent-0
mini-nortelog   web-58bcfd4747-znk9g           1/1   Running   ...   k3d-mini-nortelog-agent-0
web -> 200
envios -> 200
adminer -> 200
/var/run/postgresql:5432 - accepting connections
```

Los tres nodos vuelven a estar Ready y todo responde. En agent-1 solo queda `svclb-traefik`, que va en todos los nodos. Kubernetes no devuelve los Pods a su nodo original: se quedan donde los recolocó, y casi todos han acabado en agent-0.

### Conclusiones

| Servicio | ¿Sigue respondiendo? | ¿Se recupera solo? | ¿Cuánto tarda? |
|---|---|---|---|
| Web (2 réplicas) | Sí, si tiene una copia en otro nodo y Traefik está vivo | Sí | Alrededor de 1 minuto, lo que tarda el nodo en pasar a NotReady |
| Envíos (3 réplicas) | Igual que la web | Sí | Alrededor de 1 minuto |
| Adminer (1 réplica) | No, si su única copia estaba en el nodo caído | Sí, se recrea en otro nodo | Unos 5 minutos y medio |
| PostgreSQL (1 réplica) | No, si estaba en el nodo caído | No: su disco local-path está en ese nodo | Hasta que el nodo vuelve |
| Traefik (1 réplica) | Si cae, se cortan las tres webs a la vez | Sí, se recrea en otro nodo | Unos 6 minutos |

Lo que más me ha enseñado esta prueba es que tener varias réplicas no basta si hay una pieza única por la que pasa todo, como Traefik con una sola copia, o si los datos están atados a un nodo, como pasa con local-path. Los 5 minutos son el tiempo que Kubernetes espera por defecto antes de dar por perdidos los Pods de un nodo que no responde.

---

## 6. Persistencia en tres niveles

Objetivo: crear una tabla `envios` con 3 filas y comprobar si los datos sobreviven a borrar el Pod de PostgreSQL, a parar y arrancar el clúster, y a borrarlo y crearlo de nuevo.

Creo la tabla:

```
$ echo "CREATE TABLE envios (id SERIAL PRIMARY KEY, codigo VARCHAR(20), destino VARCHAR(50), estado VARCHAR(20)); INSERT INTO envios (codigo, destino, estado) VALUES ('NL-0001', 'Bilbao', 'En reparto'), ('NL-0002', 'Oviedo', 'Entregado'), ('NL-0003', 'Santander', 'En almacén');" | kubectl -n mini-nortelog exec -i deploy/postgres -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
CREATE TABLE
INSERT 0 3
```

Para consultarla uso siempre el mismo comando:

```
kubectl -n mini-nortelog exec deploy/postgres -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT * FROM envios;"'
```

### Dónde guarda los datos local-path

```
$ kubectl describe pv | grep -E "Path:|Node|Claim:" ; NODO=$(kubectl get pods -n mini-nortelog -l app=postgres -o jsonpath='{.items[0].spec.nodeName}') && echo "Nodo de postgres: $NODO" && docker exec $NODO ls -la /var/lib/rancher/k3s/storage/
Claim:          mini-nortelog/postgres-datos
Node Affinity:
    Path:  /var/lib/rancher/k3s/storage/pvc-4142d13d-bab4-41ba-af64-231639fb6462_mini-nortelog_postgres-datos
Nodo de postgres: k3d-mini-nortelog-agent-1
total 12
drwx------ 3 root root 4096 Dec 17 08:43 .
drwxr-xr-x 5 root root 4096 Dec 17 08:42 ..
drwxrwxrwx 3 root root 4096 Dec 17 08:44 pvc-4142d13d-bab4-41ba-af64-231639fb6462_mini-nortelog_postgres-datos
```

Esta es la clave de toda la prueba. local-path no guarda los datos en un disco aparte: crea una carpeta normal dentro del nodo donde está el Pod, en `/var/lib/rancher/k3s/storage/`. Y en k3d cada nodo es un contenedor de Docker, así que esa carpeta está dentro del sistema de ficheros del contenedor `k3d-mini-nortelog-agent-1`. El volumen además queda atado a ese nodo (`Node Affinity`).

### a) Borrar el Pod de PostgreSQL

```
$ kubectl delete pod -n mini-nortelog -l app=postgres && kubectl rollout status deployment/postgres -n mini-nortelog && kubectl -n mini-nortelog exec deploy/postgres -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT * FROM envios;"'
pod "postgres-64c5bf8948-5rs4l" deleted from mini-nortelog namespace
Waiting for deployment "postgres" rollout to finish: 0 of 1 updated replicas are available...
deployment "postgres" successfully rolled out
 id | codigo  |  destino  |   estado
----+---------+-----------+------------
  1 | NL-0001 | Bilbao    | En reparto
  2 | NL-0002 | Oviedo    | Entregado
  3 | NL-0003 | Santander | En almacén
(3 rows)
```

Resultado: los datos siguen. Al borrar el Pod se borra el contenedor de PostgreSQL, pero no la carpeta del volumen. El Pod nuevo se coloca en el mismo nodo (el volumen está atado a él), monta la misma carpeta y encuentra la base de datos tal como estaba.

### b) Parar y arrancar el clúster

```
$ make stop && make start && kubectl wait --for=condition=Available deployment/postgres -n mini-nortelog --timeout=180s && kubectl -n mini-nortelog exec deploy/postgres -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT * FROM envios;"'
k3d cluster stop mini-nortelog
INFO[0000] Stopping cluster 'mini-nortelog'
INFO[0008] Stopped cluster 'mini-nortelog'
k3d cluster start mini-nortelog
...
INFO[0022] Started cluster 'mini-nortelog'
deployment.apps/postgres condition met
 id | codigo  |  destino  |   estado
----+---------+-----------+------------
  1 | NL-0001 | Bilbao    | En reparto
  2 | NL-0002 | Oviedo    | Entregado
  3 | NL-0003 | Santander | En almacén
(3 rows)
```

Resultado: los datos siguen. `k3d cluster stop` para los contenedores de los nodos, pero no los borra. Un contenedor parado conserva su sistema de ficheros, así que la carpeta del volumen sigue dentro de agent-1. Al arrancar, el nodo vuelve con todo lo que tenía.

### c) Borrar el clúster y crearlo de nuevo

```
$ make destroy && make cluster images secret deploy && kubectl -n mini-nortelog exec deploy/postgres -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT * FROM envios;"'
...
deployment.apps/adminer condition met
deployment.apps/envios condition met
deployment.apps/postgres condition met
deployment.apps/web condition met
ERROR:  relation "envios" does not exist
LINE 1: SELECT * FROM envios;
                      ^
command terminated with exit code 1
```

Resultado: los datos se pierden. `k3d cluster delete` borra los contenedores de los nodos, y con ellos su sistema de ficheros y la carpeta de local-path. El clúster nuevo crea un volumen vacío y PostgreSQL arranca con una base de datos nueva, sin la tabla.

El enunciado dice `make destroy` y `make cluster deploy`, pero he tenido que añadir `secret`: el Secret con las credenciales también desaparece al borrar el clúster, y sin él PostgreSQL no puede arrancar. También he añadido `images`, por lo que cuento a continuación.

### Problema durante el nivel c

La primera vez que hice este nivel usé `make destroy && make cluster secret deploy`, y `make deploy` falló:

```
kubectl -n mini-nortelog wait --for=condition=Available deployment --all --timeout=180s
timed out waiting for the condition on deployments/adminer
timed out waiting for the condition on deployments/envios
timed out waiting for the condition on deployments/postgres
timed out waiting for the condition on deployments/web
make: *** [Makefile:33: deploy] Error 1
```

En un clúster recién creado ningún nodo tiene las imágenes, y cada uno tiene que descargarlas de Docker Hub por su cuenta. Ese día había creado varios clústeres seguidos y los Pods no llegaron a arrancar en los 3 minutos que espera el Makefile. No miré el motivo exacto en los eventos del Pod, pero lo más probable es que las descargas fueran lentas o que Docker Hub las estuviera limitando, porque sin cuenta solo permite unas pocas descargas por hora desde la misma conexión. Lo arreglé con `make images`, que mete en los nodos las imágenes que ya tengo en mi Docker, y luego `make deploy`. Desde entonces, para recrear el clúster uso `make cluster images secret deploy`.

### Resumen

| Nivel | ¿Sobreviven los datos? | Por qué |
|---|---|---|
| a) Borrar el Pod | Sí | La carpeta del volumen está en el nodo, no en el Pod |
| b) `make stop` y `make start` | Sí | Los contenedores de los nodos se paran pero no se borran |
| c) `make destroy` y volver a crear | No | Se borran los contenedores de los nodos y, con ellos, la carpeta |

En un entorno real esto se resolvería con copias de seguridad de la base de datos (por ejemplo con `pg_dump`) y con un almacenamiento que no dependa de un único nodo, como un disco de red o un servicio de base de datos gestionado.

---

## 7. Reconstrucción total

Objetivo: desde un clúster borrado hasta las 3 URLs funcionando, midiendo el tiempo.

```
$ make destroy && time make cluster secret deploy test
k3d cluster delete mini-nortelog
...
INFO[0005] Successfully deleted cluster mini-nortelog!
k3d cluster create --config k3d/cluster.yaml
...
INFO[0020] Cluster 'mini-nortelog' created successfully!
...
deployment "traefik" successfully rolled out
...
secret/postgres-credenciales created
...
Las 3 URLs responden correctamente

real    5m36.442s
user    0m2.332s
sys     0m2.617s
```

Resultado: desde cero hasta las 3 URLs funcionando tarda 5 minutos y 36 segundos. Crear el clúster en sí son solo 20 segundos. El resto es esperar a que se instale Traefik y a que los nodos descarguen las imágenes de Docker Hub. Después lo comprobé en el navegador de Windows: `http://web.nortelog.localhost:8080` enseña la página de NorteLog, `http://envios.nortelog.localhost:8080` responde con el nombre del Pod y `http://adminer.nortelog.localhost:8080` muestra la pantalla de acceso con el servidor `postgres` ya relleno.

El mismo proceso lo hace la pipeline de GitHub Actions en cada push, en una máquina limpia, y termina en verde.
