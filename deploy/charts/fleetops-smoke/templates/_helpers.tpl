{{/* The tag the deployments must run: expectedTag, or the image's own tag. */}}
{{- define "fleetops-smoke.expectedTag" -}}
{{ .Values.expectedTag | default .Values.image.tag }}
{{- end -}}

{{/* repository:tag@digest, or repository:tag without a digest. */}}
{{- define "fleetops-smoke.image" -}}
{{- if .Values.image.requireDigest }}
{{- $_ := required "image.digest is not set, and this environment requires one: is envs/<env>/images/smoke.yaml among the values files? (ADR-0011, EL-036)" .Values.image.digest }}
{{- end -}}
{{ .Values.image.repository }}:{{ .Values.image.tag }}{{ with .Values.image.digest }}@{{ . }}{{ end }}
{{- end -}}
