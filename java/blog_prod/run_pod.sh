#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   ./run_pod.sh [podman|k8s] [tag]
#
# Examples:
#   ./run_pod.sh podman v1
#   ./run_pod.sh k8s 20260301
#
# Notes:
# - Web UI will be exposed on hostPort 8080 (http://<HOST>:8080/)
# - Images:
#     registry.dustbox.kr/lab/blog/web:<tag>
#     registry.dustbox.kr/lab/blog/api:<tag>
#     registry.dustbox.kr/lab/blog/db:<tag>
#
# Optional:
#   export PUSH=1   # push after build (requires prior `podman login registry.dustbox.kr`)

MODE="${1:-podman}"          # podman | k8s
TAG="${2:-v1}"
PUSH="${PUSH:-0}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REGISTRY="registry.dustbox.kr"
NS="lab/blog"

WEB_IMG="${REGISTRY}/${NS}/web:${TAG}"
API_IMG="${REGISTRY}/${NS}/api:${TAG}"
DB_IMG="${REGISTRY}/${NS}/db:${TAG}"

echo "[1/5] Build WAR (skip tests)"
mvn -f "$ROOT_DIR/blog/blog/pom.xml" -DskipTests clean package

echo "[2/5] Build images"
podman build --pull=always -t "$WEB_IMG" -f "$ROOT_DIR/blog/Containerfile.web" "$ROOT_DIR"
podman build --pull=always -t "$API_IMG" -f "$ROOT_DIR/blog/Containerfile.api" "$ROOT_DIR"
podman build --pull=always -t "$DB_IMG"  -f "$ROOT_DIR/blog/Containerfile.db"  "$ROOT_DIR"

if [[ "$PUSH" == "1" ]]; then
  echo "[3/5] Push images (requires: podman login ${REGISTRY})"
  podman push "$WEB_IMG"
  podman push "$API_IMG"
  podman push "$DB_IMG"
else
  echo "[3/5] Skip push (set PUSH=1 to push)"
fi

echo "[4/5] Render deploy.yaml with tag=$TAG"
RENDERED="/tmp/blog-deploy.${TAG}.yaml"
sed -e "s|registry.dustbox.kr/lab/blog/web:v1|$WEB_IMG|g"         -e "s|registry.dustbox.kr/lab/blog/api:v1|$API_IMG|g"         -e "s|registry.dustbox.kr/lab/blog/db:v1|$DB_IMG|g"         "$ROOT_DIR/blog/deploy.yaml" > "$RENDERED"

echo "[5/5] Deploy: $MODE"
if [[ "$MODE" == "podman" ]]; then
  podman play kube --replace "$RENDERED"
  echo
  echo "Done!"
  echo "UI: http://$(hostname -I 2>/dev/null | awk '{print $1}')":8080/
elif [[ "$MODE" == "k8s" ]]; then
  kubectl delete pod blog-pod --ignore-not-found=true
  kubectl apply -f "$RENDERED"
  kubectl get pod blog-pod -o wide
  echo
  echo "Done!"
  echo "UI: http://<NODE-IP>:8080/"
else
  echo "Unknown mode: $MODE (use: podman|k8s)" >&2
  exit 1
fi
