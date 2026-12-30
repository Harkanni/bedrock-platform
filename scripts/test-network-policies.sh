#!/usr/bin/env bash
# Checks the network policies by trying to connect, from two test pods:
#   - fake-ui has the ui pod's labels, so it shows what a hacked ui could reach.
#   - stranger has no labels, like any other pod in the namespace.
set -euo pipefail

NAMESPACE=retail-app
IMAGE=public.ecr.aws/docker/library/busybox:1.36
failed=0

clean_up() {
  kubectl delete pod fake-ui stranger -n "$NAMESPACE" --ignore-not-found --now >/dev/null
}
trap clean_up EXIT
clean_up

# Not all of ui's labels, so that the ui Service doesn't send it visitors.
kubectl run fake-ui -n "$NAMESPACE" --image="$IMAGE" --restart=Never \
  --labels=app.kubernetes.io/name=ui,app.kubernetes.io/component=service \
  -- sleep 600 >/dev/null
kubectl run stranger -n "$NAMESPACE" --image="$IMAGE" --restart=Never \
  -- sleep 600 >/dev/null
kubectl wait pod/fake-ui pod/stranger -n "$NAMESPACE" --for=condition=Ready --timeout=2m >/dev/null

echo "Giving the policies time to reach the new pods..."
sleep "${SETTLE_SECONDS:-20}"

# check POD open|blocked HOST PORT
check() {
  local pod="$1" expected="$2" host="$3" port="$4" actual=blocked
  if kubectl exec -n "$NAMESPACE" "$pod" -- nc -z -w 3 "$host" "$port" >/dev/null 2>&1; then
    actual=open
  fi
  if [ "$actual" = "$expected" ]; then
    printf 'PASS  '
  else
    printf 'FAIL  '
    failed=1
  fi
  printf '%-9s -> %-36s %s\n' "$pod" "${host%%.*}:$port" "$actual"
}

mysql=$(kubectl get configmap catalog -n "$NAMESPACE" \
  -o jsonpath='{.data.RETAIL_CATALOG_PERSISTENCE_ENDPOINT}')

check fake-ui open catalog 80
check fake-ui open carts 80
check fake-ui open checkout 80
check fake-ui open orders 80
check fake-ui blocked checkout-redis 6379
check fake-ui blocked orders-rabbitmq 5672
check fake-ui blocked "${mysql%:*}" "${mysql##*:}"
check stranger blocked ui 80
check stranger blocked catalog 80
check stranger blocked checkout-redis 6379

exit "$failed"
