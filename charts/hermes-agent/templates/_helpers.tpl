{{/*
Chart-private named templates. Shared behaviour lives in the common library
chart (see ../common/templates/_helpers.tpl).
*/}}

{{/*
Name of the ConfigMap holding the non-secret environment variables.
Usage: include "hermes-agent.envConfigMapName" $
*/}}
{{- define "hermes-agent.envConfigMapName" -}}
{{- printf "%s-env" (include "common.fullname" .) -}}
{{- end -}}

{{/*
Name of the ConfigMap holding the chart-managed config.yaml.
Usage: include "hermes-agent.configConfigMapName" $
*/}}
{{- define "hermes-agent.configConfigMapName" -}}
{{- printf "%s-config" (include "common.fullname" .) -}}
{{- end -}}

{{/*
Name of the Secret holding the credentials: either the one the user manages or
the one this chart renders.
Usage: include "hermes-agent.secretName" $
*/}}
{{- define "hermes-agent.secretName" -}}
{{- .Values.secret.existingSecret | default (printf "%s-secret" (include "common.fullname" .)) -}}
{{- end -}}

{{/*
Rendered config.yaml contents. Used both by the ConfigMap and by the checksum
stored in the PVC marker.
Usage: include "hermes-agent.configYaml" $
*/}}
{{- define "hermes-agent.configYaml" -}}
{{- toYaml .Values.hermes.config -}}
{{- end -}}

{{/*
Validate the combinations this chart cannot support. Rendering stops with a
message that names the value to change; this is deliberately a hard failure
instead of a silently ignored setting.

Usage: include "hermes-agent.validate" $
*/}}
{{- define "hermes-agent.validate" -}}
{{- if ne (int .Values.replicaCount) 1 -}}
{{- fail "hermes-agent: replicaCount must be 1 - a second replica would share one HERMES_HOME PVC and poll the same bot tokens" -}}
{{- end -}}
{{- if .Values.autoscaling.enabled -}}
{{- fail "hermes-agent: autoscaling.enabled must be false - this chart runs a single stateful gateway" -}}
{{- end -}}
{{- if ne .Values.workload.kind "StatefulSet" -}}
{{- fail "hermes-agent: workload.kind must be StatefulSet - the chart relies on its ordered rollout and stable Pod identity" -}}
{{- end -}}
{{- if ne .Values.persistence.mountPath "/opt/data" -}}
{{- fail "hermes-agent: persistence.mountPath must be /opt/data - the official image hardcodes HERMES_HOME and HOME to /opt/data" -}}
{{- end -}}
{{- if and .Values.persistence.enabled (not .Values.persistence.existingClaim) (eq (.Values.persistence.create | toString) "false") -}}
{{- fail "hermes-agent: persistence.create=false requires persistence.existingClaim" -}}
{{- end -}}
{{- if not (kindIs "map" (.Values.hermes.config | default dict)) -}}
{{- fail "hermes-agent: hermes.config must be a map (partial config.yaml contents)" -}}
{{- end -}}
{{- if and .Values.persistence.enabled .Values.persistence.subPath -}}
{{- if not (regexMatch "^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$" .Values.persistence.subPath) -}}
{{- fail (printf "hermes-agent: persistence.subPath %q may contain only letters, digits, dots, underscores, hyphens and slashes" .Values.persistence.subPath) -}}
{{- end -}}
{{- if has ".." (splitList "/" .Values.persistence.subPath) -}}
{{- fail (printf "hermes-agent: persistence.subPath %q must not contain .." .Values.persistence.subPath) -}}
{{- end -}}
{{- end -}}
{{- if .Values.ingress.enabled -}}
{{- $hosts := .Values.ingress.hosts | default list -}}
{{- if not $hosts -}}
{{- fail "hermes-agent: ingress.enabled requires at least one ingress.hosts entry" -}}
{{- end -}}
{{- if not (first $hosts).host -}}
{{- fail "hermes-agent: ingress.enabled requires a non-empty first hosts[].host" -}}
{{- end -}}
{{- end -}}
{{- end -}}
