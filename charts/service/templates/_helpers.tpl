{{/*
Expand the name of the chart.
*/}}
{{- define "service.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "service.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "service.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "service.labels" -}}
helm.sh/chart: {{ include "service.chart" . }}
{{ include "service.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "service.selectorLabels" -}}
app.kubernetes.io/name: {{ include "service.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "service.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "service.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Image reference: registry/repository:tag, pinned by digest when given
*/}}
{{- define "service.image" -}}
{{- $repository := printf "%s/%s" .Values.image.registry (.Values.image.repository | default (include "service.name" .)) }}
{{- $tag := required "image.tag is required" .Values.image.tag }}
{{- if eq $tag "latest" }}
{{- fail "image.tag must not be latest" }}
{{- end }}
{{- if .Values.image.digest }}
{{- printf "%s:%s@%s" $repository $tag .Values.image.digest }}
{{- else }}
{{- printf "%s:%s" $repository $tag }}
{{- end }}
{{- end }}

{{/*
Probe handler: HTTP GET on path, or a TCP check when path is empty
*/}}
{{- define "service.probe" -}}
{{- if .path }}
httpGet:
  path: {{ .path }}
  port: http
{{- else }}
tcpSocket:
  port: http
{{- end }}
{{- end }}

{{/*
NetworkPolicy peer: pods by labels, in another namespace when given
*/}}
{{- define "service.peer" -}}
- podSelector:
    matchLabels:
      {{- toYaml .podLabels | nindent 6 }}
  {{- with .namespace }}
  namespaceSelector:
    matchLabels:
      kubernetes.io/metadata.name: {{ . }}
  {{- end }}
{{- end }}

{{/*
Combinations the schema cannot express
*/}}
{{- define "service.validate" -}}
{{- if .Values.persistence.enabled }}
{{- if or .Values.autoscaling.enabled (ne (int .Values.replicaCount) 1) }}
{{- fail "persistence.enabled needs replicaCount: 1 and autoscaling off, because the volume attaches to one node at a time" }}
{{- end }}
{{- if not .Values.podSecurityContext.fsGroup }}
{{- fail "persistence.enabled needs podSecurityContext.fsGroup, the group of the container user, so it can write to the volume" }}
{{- end }}
{{- end }}
{{- if .Values.route.enabled }}
{{- if not .Values.route.hostnames }}
{{- fail "route.hostnames is required when route.enabled" }}
{{- end }}
{{- if not .Values.route.sectionName }}
{{- fail "route.sectionName is required when route.enabled: the gateway listener for the hostnames" }}
{{- end }}
{{- end }}
{{- end }}
