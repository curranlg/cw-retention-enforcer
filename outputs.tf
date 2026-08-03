output "lambda_function_arn" {
  description = "ARN of the deployed Lambda function."
  value       = aws_lambda_function.this.arn
}

output "lambda_function_name" {
  description = "Name of the deployed Lambda function."
  value       = aws_lambda_function.this.function_name
}

output "iam_role_arn" {
  description = "ARN of the IAM role used by the Lambda function."
  value       = aws_iam_role.this.arn
}

output "iam_role_name" {
  description = "Name of the IAM role used by the Lambda function."
  value       = aws_iam_role.this.name
}

output "log_group_name" {
  description = "Name of the Lambda function's own CloudWatch log group."
  value       = aws_cloudwatch_log_group.lambda.name
}

output "schedule_rule_arn" {
  description = "ARN of the EventBridge schedule rule, if enabled."
  value       = var.enable_schedule ? aws_cloudwatch_event_rule.schedule[0].arn : null
}

output "schedule_expression" {
  description = "The EventBridge schedule expression that would be (or is) used, whether or not enable_schedule is currently true."
  value       = local.schedule_expression
}
