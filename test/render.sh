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
reject "missing tag"
reject "latest tag" --set image.tag=latest
reject "unknown key" "${minimal[@]}" --set replica=3
reject "malformed digest" "${minimal[@]}" --set image.digest=abc
reject "egress without ports" "${minimal[@]}" --set 'networkPolicy.egress[0].podLabels.app=x'
reject "route without hostnames" "${minimal[@]}" --set route.enabled=true --set route.sectionName=example
reject "route without listener" "${minimal[@]}" --set route.enabled=true --set 'route.hostnames[0]=example.com'
reject "probe path without leading slash" "${minimal[@]}" --set probes.liveness.path=health
reject "no memory limit" "${minimal[@]}" --set resources.limits.memory=null
reject "volume with two replicas" "${minimal[@]}" --set persistence.enabled=true --set persistence.fsGroup=1000
reject "volume with autoscaling" "${minimal[@]}" --set replicas=1 --set persistence.enabled=true --set persistence.fsGroup=1000 --set autoscaling.enabled=true
reject "volume without fsGroup" "${minimal[@]}" --set replicas=1 --set persistence.enabled=true

labels_valid() {
  python3 -c '
import re, sys, yaml
pattern = re.compile(r"^(([A-Za-z0-9][-A-Za-z0-9_.]*)?[A-Za-z0-9])?$")
bad = []
def walk(node):
    if isinstance(node, dict):
        for key, value in node.items():
            if key in ("labels", "matchLabels") and isinstance(value, dict):
                bad.extend(f"{k}={v}" for k, v in value.items() if not pattern.match(str(v)) or len(str(v)) > 63)
            walk(value)
    elif isinstance(node, list):
        for item in node:
            walk(item)
for document in yaml.safe_load_all(sys.stdin):
    walk(document)
print("\n".join(bad))
sys.exit(1 if bad else 0)
'
}

workdir=$(mktemp -d)
trap 'rm -rf "$workdir"' EXIT
cp -r "$chart" "$workdir/service"
sed -i 's/^version: \(.*\)$/version: \1+sha256.0123456789abcdef/' "$workdir/service/Chart.yaml"
if helm template test "$workdir/service" -f "$chart/ci/full-values.yaml" | labels_valid; then
  echo "ok: label values valid with build metadata in the chart version"
else
  echo "FAIL: invalid label values with build metadata in the chart version"
  failed=1
fi

exit "$failed"
