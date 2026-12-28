#!/usr/bin/env bash
# Deletes the load balancers that Kubernetes created. Run before destroying
# the cluster: Terraform doesn't know about them, and once the cluster is gone
# nothing is left to delete them, so they would keep costing money.
set -euo pipefail

CLUSTER=project-bedrock-cluster

names=$(aws eks list-clusters --query clusters --output text)
if ! grep -qw -- "$CLUSTER" <<<"$names"; then
  echo "The cluster doesn't exist, nothing to do"
  exit 0
fi

aws eks update-kubeconfig --name "$CLUSTER"

# This waits: an Ingress only disappears once the controller has deleted its
# load balancer.
kubectl delete ingress --all --all-namespaces --timeout=5m

# Don't trust, check. Stopping here leaves the cluster running, so the
# controller is still there to finish the job on the next try.
vpc_id=$(aws eks describe-cluster --name "$CLUSTER" \
  --query cluster.resourcesVpcConfig.vpcId --output text)
left="unknown"
for _ in $(seq 1 "${MAX_CHECKS:-12}"); do
  left=$(aws elbv2 describe-load-balancers --output text \
    --query "LoadBalancers[?VpcId=='$vpc_id'].LoadBalancerName")
  [ -z "$left" ] && echo "No load balancers left" && exit 0
  echo "Waiting for: $left"
  sleep "${CHECK_SECONDS:-10}"
done
echo "::error::Load balancers still exist: $left. The cluster was not destroyed." >&2
exit 1
