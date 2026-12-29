# --- Where alerts go -------------------------------------------------------
#
#   alarm (cluster/alarms.tf) --> SNS topic --> your email
#
# The topic lives in data/ so that the email only has to be confirmed once.
# In cluster/, every Start would create it again and ask for a new click.

variable "alert_email" {
  description = "Who gets the alerts. Comes from the ALERT_EMAIL repository secret."
  type        = string
  sensitive   = true # this repo and its pull request comments are public

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.alert_email))
    error_message = "alert_email must be an email address."
  }
}

resource "aws_sns_topic" "alerts" {
  name = "bedrock-alerts"
}

# AWS emails a confirmation link first. No alerts arrive until it is clicked.
resource "aws_sns_topic_subscription" "alerts_email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}
