#!/usr/bin/env bash
set -euo pipefail

chart=charts/service
kubernetes_version=1.37.4
crds_catalog=https://raw.githubusercontent.com/datreeio/CRDs-catalog/main
failed=0

for values in "$chart"/ci/*-values.yaml; do
  echo "render $values"
  helm lint --strict "$chart" -f "$values"
  helm template test "$chart" --namespace test -f "$values" |
    kubeconform -strict -summary -kubernetes-version "$kubernetes_version" \
      -schema-location default \
      -schema-location "$crds_catalog/{{ .Group }}/{{ .ResourceKind }}_{{ .ResourceAPIVersion }}.json"
done

reject() {
  local name=$1
  shift
  if helm template test "$chart" "$@" >/dev/null 2>&1; then
    echo "FAIL: not rejected: $name"
    failed=1
  else
    echo "ok: rejected: $name"
  fi
}

minimal=(-f "$chart/ci/minimal-values.yaml")
reject "missing image"
reject "latest tag" --set image.repository=example --set image.tag=latest
reject "unknown key" "${minimal[@]}" --set replica=3
reject "malformed digest" "${minimal[@]}" --set image.digest=abc
reject "egress without ports" "${minimal[@]}" --set 'networkPolicy.egress[0].podLabels.app=x'
reject "route without hostnames" "${minimal[@]}" --set route.enabled=true --set 'route.parentRefs[0].name=gateway'
reject "route without parentRefs" "${minimal[@]}" --set route.enabled=true --set 'route.hostnames[0]=example.com'
reject "route without gateway labels" "${minimal[@]}" --set route.enabled=true --set 'route.hostnames[0]=example.com' --set 'route.parentRefs[0].name=gateway'
reject "probe path without leading slash" "${minimal[@]}" --set probes.liveness.path=health
reject "no memory limit" "${minimal[@]}" --set resources.limits.memory=null
reject "volume with two replicas" "${minimal[@]}" --set persistence.enabled=true --set persistence.fsGroup=1000
reject "volume with autoscaling" "${minimal[@]}" --set replicas=1 --set persistence.enabled=true --set persistence.fsGroup=1000 --set autoscaling.enabled=true
reject "volume without fsGroup" "${minimal[@]}" --set replicas=1 --set persistence.enabled=true

exit "$failed"
