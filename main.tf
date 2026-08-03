# Log group for the Lambda function itself, created explicitly so it has
# retention set from day one (avoiding the exact problem this function fixes).
resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${var.function_name}"
  retention_in_days = var.lambda_log_retention_days
  tags              = var.tags
}

data "archive_file" "lambda_package" {
  type        = "zip"
  source_dir  = "${path.module}/src"
  output_path = "${path.module}/build/${var.function_name}.zip"
}

resource "aws_lambda_function" "this" {
  function_name = var.function_name
  role          = aws_iam_role.this.arn
  handler       = "lambda_function.lambda_handler"
  runtime       = "python3.12"
  timeout       = var.lambda_timeout
  memory_size   = var.lambda_memory

  filename         = data.archive_file.lambda_package.output_path
  source_code_hash = data.archive_file.lambda_package.output_base64sha256

  environment {
    variables = {
      DEFAULT_RETENTION_DAYS = tostring(var.retention_days)
    }
  }

  depends_on = [
    aws_iam_role_policy.this,
    aws_cloudwatch_log_group.lambda,
  ]

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Optional scheduled trigger. Disabled by default (enable_schedule = false).
# When enabled, invokes the function on the given schedule with retention_days
# and regions taken from the module's variables, and dry_run from
# var.dry_run_default.
#
# The cron expression is built from schedule_frequency/schedule_hour/
# schedule_minute/schedule_day_of_week, all in UTC. cron() is used rather
# than rate() so the run always happens at a specific, predictable time of
# day instead of drifting relative to whenever `terraform apply` happened
# to run.
# ---------------------------------------------------------------------------
locals {
  computed_schedule_expression = var.schedule_frequency == "weekly" ? (
    "cron(${var.schedule_minute} ${var.schedule_hour} ? * ${var.schedule_day_of_week} *)"
    ) : (
    "cron(${var.schedule_minute} ${var.schedule_hour} * * ? *)"
  )

  schedule_expression = coalesce(var.schedule_expression_override, local.computed_schedule_expression)
}

resource "aws_cloudwatch_event_rule" "schedule" {
  count               = var.enable_schedule ? 1 : 0
  name                = "${var.function_name}-schedule"
  description         = "Triggers ${var.function_name} on a schedule (${var.schedule_frequency}, ${var.schedule_hour}:${format("%02d", var.schedule_minute)} UTC)"
  schedule_expression = local.schedule_expression
  tags                = var.tags
}

resource "aws_cloudwatch_event_target" "schedule" {
  count     = var.enable_schedule ? 1 : 0
  rule      = aws_cloudwatch_event_rule.schedule[0].name
  target_id = "${var.function_name}-target"
  arn       = aws_lambda_function.this.arn

  input = jsonencode({
    retention_days = var.retention_days
    regions        = var.regions
    dry_run        = var.dry_run_default
  })
}

resource "aws_lambda_permission" "allow_eventbridge" {
  count         = var.enable_schedule ? 1 : 0
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.this.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.schedule[0].arn
}
