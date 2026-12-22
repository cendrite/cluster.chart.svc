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
nameOverride: <service>
image:
  tag: <version>
data:
  postgres:
    enabled: true
  valkey:
    enabled: true
envFromSecrets: [<secret>]
```

`nameOverride` names the service: resource names, the `app.kubernetes.io/name` label and the image repository follow it (the chart is built on Helm's starter chart, `helm create`).

Defaults, overridable per service:

| Value | Default |
|---|---|
| `image.registry` / `image.repository` | `ghcr.io/cendrite` / the service name |
| `replicaCount` | `2` |
| `port` | `8080` |
| `probes.liveness.path` / `probes.readiness.path` | `/health/live` / `/health/ready` (empty: check that the port accepts connections) |
| `resources` | requests `10m` / `128Mi`, limit `256Mi` |
| `serviceAccount.automount` | `false` |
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
podSecurityContext:
  runAsUser: <uid>
  runAsGroup: <gid>
  fsGroup: <gid>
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
```

The pod always runs as non-root with the `RuntimeDefault` seccomp profile; `podSecurityContext` only sets user, group and `fsGroup`.

`persistence` gives the service its own `ReadWriteOnce` volume. Such a volume attaches to one node at a time, so it requires `replicaCount: 1`, no autoscaling and `podSecurityContext.fsGroup` (so the container user can write), and deploys replace the pod instead of rolling (`Recreate`). The volume is kept when the release is removed.

A connection needs both sides: the caller allows it under `egress` (or `data`), and the target allows the caller (under `ingress` when it uses this chart; Postgres, RabbitMQ and Valkey with a policy next to them in `cluster.gitops`).

## Testing

On every pull request:

- `ct lint` ([chart-testing](https://github.com/helm/chart-testing)): `helm lint` and the values schema against every `charts/service/ci/*-values.yaml`, plus a version increment check
- [helm-unittest](https://github.com/helm-unittest/helm-unittest): `charts/service/tests/`, including the values that must be rejected
- `ct install`: installs the chart with every CI values file into a [kind](https://kind.sigs.k8s.io/) cluster and waits for it to become ready. The CI values run [podinfo](https://github.com/stefanprodan/podinfo).

Locally:

```sh
ct lint --config ct.yaml
helm unittest charts/service
```

## Releasing

Raise `version` in `charts/service/Chart.yaml` in the pull request that changes the chart (lint fails otherwise). On merge, the release workflow publishes `oci://ghcr.io/cendrite/charts/service:<version>` and tags the commit `service-<version>`.
