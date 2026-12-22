# cluster.chart.svc

The Helm chart `service`, which deploys one Cendrite service. Every service uses the same chart; only its values differ. Defaults are what is standard for Cendrite (registry, health checks, gateway, data services); nothing in the chart is specific to one service.

## What it renders

- Deployment: non-root, read-only root filesystem, no capabilities, `RuntimeDefault` seccomp, writable `/tmp` (`emptyDir`), no Kubernetes API token, pods spread over nodes
- Service on port 80 → the container's `port`
- ServiceAccount without a token
- PersistentVolumeClaim mounted at `persistence.mountPath`, when `persistence.enabled`
- PodDisruptionBudget (one pod down at a time) when more than one replica runs
- HorizontalPodAutoscaler on CPU, when `autoscaling.enabled`
- NetworkPolicies for the traffic listed in `networkPolicy` (the namespace denies everything else)
- HTTPRoute on the Traefik gateway, when `route.enabled`, plus a policy that lets Traefik reach the service

`values.schema.json` rejects unknown keys and wrong types; the templates reject a missing image and the `latest` tag.

## Values

A service usually sets only this:

```yaml
image:
  tag: <version>
data:
  postgres:
    enabled: true
  valkey:
    enabled: true
envFromSecrets: [<secret>]
```

Defaults, overridable per service:

| Value | Default |
|---|---|
| `image.registry` / `image.repository` | `ghcr.io/cendrite` / the release name |
| `replicas` | `2` |
| `port` | `8080` |
| `probes.liveness.path` / `probes.readiness.path` | `/health/live` / `/health/ready` (empty: check that the port accepts connections) |
| `resources` | requests `10m` / `128Mi`, limit `256Mi` |
| `data.namespace` | `cendrite-data` |
| `data.postgres` / `rabbitmq` / `valkey` | off; on opens egress to Postgres `5432`, RabbitMQ `5672`, Valkey (HAProxy) `6379` |
| `route.gateway` | `traefik-gateway` in `ingress`, pods `app.kubernetes.io/name: traefik` |
| `persistence.storageClass` | `hcloud-volumes` |
| `autoscaling.enabled` | `false` |

Other values:

```yaml
image:
  digest: sha256:<digest>
imagePullSecrets: [<secret>]
env:
  <NAME>: <value>
envFromConfigMaps: [<configmap>]
networkPolicy:
  ingress:
    - namespace: <namespace, empty for the same namespace>
      podLabels:
        <label>: <value>
  egress:
    - namespace: <namespace, empty for the same namespace>
      podLabels:
        <label>: <value>
      ports: [<port>]
  internetEgress:
    ports: [<port>]
route:
  enabled: true
  hostnames: [<hostname>]
  sectionName: <gateway listener>
persistence:
  enabled: true
  mountPath: /data
  size: 10Gi
  fsGroup: <group id of the container user>
```

`persistence` gives the service its own `ReadWriteOnce` volume. Such a volume attaches to one node at a time, so it requires `replicas: 1`, no autoscaling, and deploys replace the pod instead of rolling (`Recreate`). `fsGroup` is the group of the container's user, so it can write to the volume. The volume is kept when the release is removed.

A connection needs both sides: the caller allows it under `egress` (or `data`), and the target allows the caller (under `ingress` when it uses this chart; Postgres, RabbitMQ and Valkey with a policy next to them in `cluster.gitops`).

## Testing

```sh
test/render.sh
```

Lints and renders every `charts/service/ci/*-values.yaml`, validates the output with kubeconform, and checks that invalid values are rejected. The same runs on every pull request.

## Releasing

Raise `version` in `charts/service/Chart.yaml` in the pull request that changes the chart (lint fails otherwise). On merge, the release workflow publishes `oci://ghcr.io/cendrite/charts/service:<version>` and tags the commit `service-<version>`.
