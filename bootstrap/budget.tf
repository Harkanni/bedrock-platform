variable "budget_limit" {
  description = "The budget limit amount in USD."
  type        = number
  default     = 20
}

variable "budget_threshold" {
  description = "The budget threshold percentage."
  type        = number
  default     = 80
}

variable "notification_email" {
  description = "The email address to notify when the budget is exceeded."
  type        = string
  default     = "akanniaws5@gmail.com"
}

resource "aws_budgets_budget" "monthly_budget" {
  name         = "monthly-budget"
  budget_type  = "COST"
  limit_amount = var.budget_limit
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator = "GREATER_THAN"
    notification_type   = "ACTUAL"
    threshold           = var.budget_threshold
    threshold_type      = "PERCENTAGE"
    subscriber_email_addresses = [var.notification_email]
  }
}
