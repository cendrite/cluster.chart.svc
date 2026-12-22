# cluster.chart.svc

The Helm chart `service`, which deploys one Cendrite service. Every service uses the same chart; only its values differ.

## What it renders

- Deployment: non-root, read-only root filesystem, no capabilities, `RuntimeDefault` seccomp, writable `/tmp` (`emptyDir`), no Kubernetes API token, pods spread over nodes
- Service on port 80 → the container's `port`
- ServiceAccount without a token
- PersistentVolumeClaim (Hetzner volume) mounted at `persistence.mountPath`, when `persistence.enabled`
- PodDisruptionBudget (one pod down at a time) when more than one replica runs
- HorizontalPodAutoscaler on CPU, when `autoscaling.enabled`
- NetworkPolicies for the traffic listed in `networkPolicy` (the namespace denies everything else)
- HTTPRoute on the Traefik gateway, when `route.enabled`, plus a policy that lets Traefik reach the pods

`values.schema.json` rejects unknown keys and wrong types; the templates reject a missing image and the `latest` tag.

## Values

```yaml
image:
  repository: ghcr.io/cendrite/<service>
  tag: <version>
  digest: sha256:<digest>
imagePullSecrets: [<secret>]
replicas: 2
port: 8080
env:
  <NAME>: <value>
envFromSecrets: [<secret>]
envFromConfigMaps: [<configmap>]
probes:
  liveness:
    path: /health/live
  readiness:
    path: /health/ready
resources:
  requests:
    cpu: 10m
    memory: 128Mi
  limits:
    memory: 256Mi
persistence:
  enabled: false
  mountPath: /data/files
  size: 10Gi
  fsGroup: 1654
autoscaling:
  enabled: false
  minReplicas: 2
  maxReplicas: 4
  cpuUtilization: 80
networkPolicy:
  ingress:
    - podLabels:
        app.kubernetes.io/name: <caller in the same namespace>
  egress:
    - namespace: cendrite-data
      podLabels:
        cnpg.io/cluster: postgres
      ports: [5432]
  internetEgress:
    ports: [443]
route:
  enabled: true
  hostnames: [api.c1.cendrite.com]
  parentRefs:
    - name: traefik-gateway
      namespace: ingress
      sectionName: api-c1
```

Without a probe `path`, the probes check that the port accepts connections.

`autoscaling` is off by default.

`persistence` gives the service its own Hetzner volume. A volume attaches to one node at a time, so it requires `replicas: 1`, no autoscaling, and deploys replace the pod instead of rolling (`Recreate`). `fsGroup` is the group of the container's user, so it can write to the volume (1654 in the .NET images). The volume is kept when the release is removed.

A connection needs both sides: the caller lists the target under `egress`, the target lists the caller under `ingress` (or, for Postgres, RabbitMQ and Valkey, a policy next to them in `cluster.gitops`).

## Testing

```sh
test/render.sh
```

Lints and renders every `charts/service/ci/*-values.yaml`, validates the output with kubeconform, and checks that invalid values are rejected. The same runs on every pull request.

## Releasing

Raise `version` in `charts/service/Chart.yaml` in the pull request that changes the chart (lint fails otherwise). On merge, the release workflow publishes `oci://ghcr.io/cendrite/charts/service:<version>` and tags the commit `service-<version>`.
