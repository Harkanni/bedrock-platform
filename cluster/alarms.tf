# --- Alarms ----------------------------------------------------------------
#
# Two alarms are about what customers feel, and would wake someone up. The
# third is an early warning that can wait until working hours. They all go to
# the same email here; a real team would send the first two to a pager.
#
# They live in cluster/ so that they disappear on Stop. Otherwise a stopped
# cluster would look like an outage.
#
# treat_missing_data = "notBreaching": no numbers means no problem. After a
# Start there are none until the store is installed. The downside is that the
# alarms also stay quiet if the metrics themselves stop arriving.

data "aws_caller_identity" "alarms" {}

locals {
  # Built from its parts instead of read from data/'s outputs, because a pull
  # request can't see an output that hasn't been applied yet.
  alerts_topic_arn = "arn:aws:sns:us-east-1:${data.aws_caller_identity.alarms.account_id}:bedrock-alerts"
}

# 1. Customers are getting errors.
#
# Counts 5xx answers from the store's pods. The query covers every load
# balancer in the region, because Kubernetes creates ours under a new name each
# time, so there is no fixed name to put here.
resource "aws_cloudwatch_metric_alarm" "store_errors" {
  alarm_name          = "bedrock-store-errors"
  alarm_description   = "URGENT: customers are getting server errors. Look at the application log group first."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 5
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "errors"
    label       = "Server errors in 5 minutes"
    period      = 300
    return_data = true
    expression  = "SELECT SUM(HTTPCode_Target_5XX_Count) FROM SCHEMA(\"AWS/ApplicationELB\", LoadBalancer)"
  }

  alarm_actions = [local.alerts_topic_arn]
  ok_actions    = [local.alerts_topic_arn] # also say when it is over
}

# 2. The store is down: no ui pod is ready to serve anyone.
resource "aws_cloudwatch_metric_alarm" "store_down" {
  alarm_name          = "bedrock-store-down"
  alarm_description   = "URGENT: the store has no healthy ui pods. Run: kubectl describe pods -n retail-app"
  namespace           = "ContainerInsights"
  metric_name         = "replicas_ready"
  statistic           = "Maximum"
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  period              = 60
  evaluation_periods  = 3 # three minutes, so a normal restart doesn't alert
  treat_missing_data  = "notBreaching"

  dimensions = {
    ClusterName = aws_eks_cluster.project_bedrock.name
    Namespace   = "retail-app"
    PodName     = "ui" # the Deployment's name, not a single pod's
  }

  alarm_actions = [local.alerts_topic_arn]
  ok_actions    = [local.alerts_topic_arn]
}

# 3. Early warning: the cluster has grown as far as it is allowed to.
#
# The Cluster Autoscaler adds nodes by itself, up to max_size in main.tf. Once
# it gets there, the next busy moment has nowhere to go: new pods stay Pending
# and the store slows down.
resource "aws_cloudwatch_metric_alarm" "nodes_at_maximum" {
  alarm_name          = "bedrock-nodes-at-maximum"
  alarm_description   = "WARNING: the cluster is at its maximum number of nodes. Raise max_size soon, or find out what is using them."
  namespace           = "ContainerInsights"
  metric_name         = "cluster_node_count"
  statistic           = "Maximum"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = aws_eks_node_group.project_bedrock.scaling_config[0].max_size
  period              = 300
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  dimensions = {
    ClusterName = aws_eks_cluster.project_bedrock.name
  }

  alarm_actions = [local.alerts_topic_arn]
  ok_actions    = [local.alerts_topic_arn]
}
