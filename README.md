# cluster.chart.svc

The Helm chart `service`, which deploys one service. Every service uses the same chart; only its values differ. The chart knows nothing about any particular service or cluster: everything specific is in the values.

## What it renders

- Deployment: non-root, read-only root filesystem, no capabilities, `RuntimeDefault` seccomp, writable `/tmp` (`emptyDir`), no Kubernetes API token, pods spread over nodes
- Service on port 80 → the container's `port`
- ServiceAccount without a token
- PersistentVolumeClaim mounted at `persistence.mountPath`, when `persistence.enabled`
- PodDisruptionBudget (one pod down at a time) when more than one replica runs
- HorizontalPodAutoscaler on CPU, when `autoscaling.enabled`
- NetworkPolicies for the traffic listed in `networkPolicy` (the namespace denies everything else)
- HTTPRoute on the given gateway, when `route.enabled`, plus a policy that lets the gateway's pods reach the service

`values.schema.json` rejects unknown keys and wrong types; the templates reject a missing image and the `latest` tag.

## Values

```yaml
image:
  repository: <registry>/<image>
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
    path: <path>
  readiness:
    path: <path>
resources:
  requests:
    cpu: 10m
    memory: 128Mi
  limits:
    memory: 256Mi
persistence:
  enabled: false
  mountPath: /data
  size: 10Gi
  storageClass: <storage class, empty for the cluster default>
  fsGroup: <group id of the container user>
autoscaling:
  enabled: false
  minReplicas: 2
  maxReplicas: 4
  cpuUtilization: 80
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
  enabled: false
  hostnames: [<hostname>]
  parentRefs:
    - name: <gateway>
      namespace: <gateway namespace>
      sectionName: <listener>
  gateway:
    namespace: <namespace of the gateway pods>
    podLabels:
      <label>: <value>
```

Without a probe `path`, the probes check that the port accepts connections.

`autoscaling` is off by default.

`persistence` gives the service its own `ReadWriteOnce` volume. Such a volume attaches to one node at a time, so it requires `replicas: 1`, no autoscaling, and deploys replace the pod instead of rolling (`Recreate`). `fsGroup` is the group of the container's user, so it can write to the volume. The volume is kept when the release is removed.

A connection needs both sides: the caller lists the target under `egress`, and the target allows the caller (under `ingress` when it uses this chart, otherwise with its own policy).

## Testing

```sh
test/render.sh
```

Lints and renders every `charts/service/ci/*-values.yaml`, validates the output with kubeconform, and checks that invalid values are rejected. The same runs on every pull request.

## Releasing

Raise `version` in `charts/service/Chart.yaml` in the pull request that changes the chart (lint fails otherwise). On merge, the release workflow publishes `oci://ghcr.io/cendrite/charts/service:<version>` and tags the commit `service-<version>`.
