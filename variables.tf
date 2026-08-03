variable "aws_region" {
  description = <<-EOT
    AWS region used to configure the provider (i.e. where the Lambda
    function, its IAM role, and its own log group are created). This is
    unrelated to which regions the function scans -- that's controlled by
    var.regions.
  EOT
  type        = string
  default     = "us-east-1"
}

variable "function_name" {
  description = "Name for the Lambda function and its associated IAM role/log group."
  type        = string
  default     = "cw-log-retention-enforcer"
}

variable "retention_days" {
  description = <<-EOT
    Default retention (in days) to apply to any log group found with no
    retention policy set. Must be a value CloudWatch Logs accepts:
    1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096,
    1827, 2192, 2557, 2922, 3288, 3653.
    This is passed to the function as its default event input; it can be
    overridden per-invocation if you invoke the function manually.
  EOT
  type        = number
  default     = 90

  validation {
    condition = contains(
      [1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545,
      731, 1096, 1827, 2192, 2557, 2922, 3288, 3653],
      var.retention_days
    )
    error_message = "retention_days must be a value supported by CloudWatch Logs PutRetentionPolicy."
  }
}

variable "regions" {
  description = <<-EOT
    List of AWS regions the function is allowed to scan and modify.
    Also used to scope the IAM policy's resource ARNs to just these regions.
    Leave empty to allow all regions (the function will discover and scan
    every enabled region in the account at runtime, and the IAM policy will
    use a wildcard region in its resource ARNs).
  EOT
  type        = list(string)
  default     = []
}

variable "dry_run_default" {
  description = "Default value for dry_run in the event payload used by the schedule trigger, if enabled. Manual invocations can override this."
  type        = bool
  default     = false
}

variable "lambda_timeout" {
  description = "Lambda timeout in seconds. Scanning many regions/log groups can take a while; max is 900."
  type        = number
  default     = 900

  validation {
    condition     = var.lambda_timeout > 0 && var.lambda_timeout <= 900
    error_message = "lambda_timeout must be between 1 and 900 seconds."
  }
}

variable "lambda_memory" {
  description = "Lambda memory in MB. This workload is I/O-bound, so the default is intentionally low."
  type        = number
  default     = 256
}

variable "lambda_log_retention_days" {
  description = "Retention (in days) applied to the Lambda function's own CloudWatch log group."
  type        = number
  default     = 30
}

variable "enable_schedule" {
  description = "If true, creates an EventBridge rule to invoke the function on a schedule. Disabled by default -- must be explicitly turned on."
  type        = bool
  default     = false
}

variable "schedule_frequency" {
  description = "How often to run when enable_schedule is true: \"daily\" or \"weekly\". Ignored if schedule_expression_override is set."
  type        = string
  default     = "daily"

  validation {
    condition     = contains(["daily", "weekly"], var.schedule_frequency)
    error_message = "schedule_frequency must be either \"daily\" or \"weekly\"."
  }
}

variable "schedule_hour" {
  description = "UTC hour (0-23) to run the scheduled invocation. Used to build the cron expression for both daily and weekly frequencies."
  type        = number
  default     = 3

  validation {
    condition     = var.schedule_hour >= 0 && var.schedule_hour <= 23
    error_message = "schedule_hour must be between 0 and 23."
  }
}

variable "schedule_minute" {
  description = "UTC minute (0-59) to run the scheduled invocation."
  type        = number
  default     = 0

  validation {
    condition     = var.schedule_minute >= 0 && var.schedule_minute <= 59
    error_message = "schedule_minute must be between 0 and 59."
  }
}

variable "schedule_day_of_week" {
  description = "Day of week to run on, only used when schedule_frequency = \"weekly\". One of MON, TUE, WED, THU, FRI, SAT, SUN."
  type        = string
  default     = "MON"

  validation {
    condition     = contains(["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"], var.schedule_day_of_week)
    error_message = "schedule_day_of_week must be one of MON, TUE, WED, THU, FRI, SAT, SUN."
  }
}

variable "schedule_expression_override" {
  description = <<-EOT
    Optional escape hatch: a raw EventBridge schedule expression (rate(...) or
    cron(...)) that, if set, is used verbatim instead of the value computed
    from schedule_frequency/schedule_hour/schedule_minute/schedule_day_of_week.
    Leave as null to use the friendlier frequency-based variables.
  EOT
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags applied to all resources created by this module."
  type        = map(string)
  default     = {}
}
