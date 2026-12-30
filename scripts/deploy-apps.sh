#!/usr/bin/env bash
# Installs everything that runs inside the cluster. Run it after Start.
# It is safe to run again: Helm and kubectl only change what is different.
#
# Needs: aws, kubectl, helm and git.
set -euo pipefail

CLUSTER=project-bedrock-cluster
REGION=us-east-1
EXTERNAL_SECRETS_VERSION=3.0.0
LOAD_BALANCER_CONTROLLER_VERSION=3.8.0 # keep in step with cluster/policies/
CLUSTER_AUTOSCALER_VERSION=9.59.0 # for Kubernetes 1.35: must match the cluster
STORE_VERSION=1.6.3

cd "$(dirname "$0")/.."

echo "==> Connecting to $CLUSTER"
aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER"
vpc_id=$(aws eks describe-cluster --region "$REGION" --name "$CLUSTER" \
  --query cluster.resourcesVpcConfig.vpcId --output text)

# Pods only get a Pod Identity role if it is linked before they start, so stop
# here if Terraform hasn't created the links yet.
linked=$(aws eks list-pod-identity-associations --region "$REGION" \
  --cluster-name "$CLUSTER" --query 'associations[].serviceAccount' --output text)
for account in aws-load-balancer-controller cluster-autoscaler external-secrets carts; do
  if ! grep -qw -- "$account" <<<"$linked"; then
    echo "$account has no AWS role yet. Is a pipeline run on main waiting for approval?" >&2
    exit 1
  fi
done

echo "==> Load Balancer Controller"
# The service account name must match cluster/load-balancer.tf.
helm upgrade --install aws-load-balancer-controller aws-load-balancer-controller \
  --repo https://aws.github.io/eks-charts \
  --version "$LOAD_BALANCER_CONTROLLER_VERSION" \
  --namespace kube-system \
  --set clusterName="$CLUSTER" \
  --set region="$REGION" \
  --set vpcId="$vpc_id" \
  --set serviceAccount.name=aws-load-balancer-controller \
  --set enableServiceMutatorWebhook=false \
  --wait --timeout 5m

echo "==> Cluster Autoscaler"
# It finds our nodes by a tag that EKS puts on them. Every store pod has a small
# temporary disk, and by default that would stop it from ever removing a node.
helm upgrade --install cluster-autoscaler cluster-autoscaler \
  --repo https://kubernetes.github.io/autoscaler \
  --version "$CLUSTER_AUTOSCALER_VERSION" \
  --namespace kube-system \
  --set fullnameOverride=cluster-autoscaler \
  --set rbac.serviceAccount.name=cluster-autoscaler \
  --set autoDiscovery.clusterName="$CLUSTER" \
  --set awsRegion="$REGION" \
  --set extraArgs.skip-nodes-with-local-storage=false \
  --set extraArgs.scale-down-unneeded-time=5m \
  --wait --timeout 5m

echo "==> External Secrets"
helm upgrade --install external-secrets \
  oci://ghcr.io/external-secrets/charts/external-secrets \
  --version "$EXTERNAL_SECRETS_VERSION" \
  --namespace external-secrets --create-namespace \
  --wait --timeout 5m

echo "==> Database passwords"
kubectl create namespace retail-app --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f apps/external-secrets/
kubectl wait externalsecret --all -n retail-app --for=condition=Ready --timeout=2m

echo "==> Retail store"
# From GitHub, because the public registry rejects saved, expired logins.
chart=../retail-store-sample-app
if [ ! -d "$chart" ]; then
  git clone --quiet --depth 1 --branch "v$STORE_VERSION" \
    https://github.com/aws-containers/retail-store-sample-app "$chart"
fi
helm dependency build "$chart/src/app/chart"
helm upgrade --install retail-store "$chart/src/app/chart" \
  --namespace retail-app -f apps/retail-store/values.yaml \
  --wait --timeout 10m

echo "==> Network policies"
kubectl apply -f apps/retail-store/network-policies.yaml

echo "==> Public address"
kubectl apply -f apps/retail-store/ingress.yaml
if ! kubectl wait ingress/ui -n retail-app --timeout=5m \
  --for=jsonpath='{.status.loadBalancer.ingress[0].hostname}'; then
  echo "No address yet. To see why: kubectl describe ingress ui -n retail-app" >&2
  exit 1
fi
address=$(kubectl get ingress ui -n retail-app \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')

echo
echo "Done. The load balancer needs another 2 to 3 minutes before it answers."
echo "Address: https://$address"
