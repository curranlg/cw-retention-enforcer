# terraform-cw-log-retention

Terraform module that deploys the CloudWatch Log Group Retention Enforcer
Lambda function, along with a least-privilege IAM role and (optionally) a
scheduled trigger.

## Structure
```
.
├── main.tf        # Lambda function, packaging, log group, optional schedule
├── iam.tf          # IAM role and least-privilege policy
├── variables.tf    # Input variables
├── outputs.tf      # Module outputs
├── versions.tf     # Provider/version constraints
└── src/
    └── lambda_function.py   # Function source (zipped automatically by main.tf)
```

## What gets created
- `aws_cloudwatch_log_group` for the Lambda's own logs (retention set up front)
- `aws_iam_role` + `aws_iam_role_policy` scoped to the minimum required actions
- `aws_lambda_function`, packaged automatically from `src/` via `archive_file`
- Optionally, an `aws_cloudwatch_event_rule` + target + permission to run the
  function on a schedule (disabled by default — see `enable_schedule`)

## IAM permissions granted
| Action | Scope | Why |
|---|---|---|
| `ec2:DescribeRegions` | `*` (no resource-level support) | Discover enabled regions when none are specified |
| `logs:DescribeLogGroups`, `logs:PutRetentionPolicy` | Log groups in `var.regions`, or all regions if unset | Core function of the tool |
| `logs:CreateLogStream`, `logs:PutLogEvents` | The function's own log group only | Lambda's own execution logs |

Note `logs:CreateLogGroup` is deliberately **not** granted — the function's
log group is created by Terraform, not by the Lambda service at runtime.

If you pass a specific `regions` list, the policy's resource ARNs are scoped
to just those regions rather than using a wildcard, tightening the blast
radius of the role.

## Usage

```hcl
module "cw_log_retention" {
  source = "./terraform-cw-log-retention"

  function_name  = "cw-log-retention-enforcer"
  retention_days = 90

  # Optional: restrict scope to specific regions (also tightens IAM policy)
  regions = ["us-east-1", "eu-west-1"]

  tags = {
    Environment = "prod"
    ManagedBy   = "terraform"
  }
}
```

### Run on a schedule (optional)
Scheduling is off by default (`enable_schedule = false`). Turn it on and pick
a cadence:

**Nightly, 3:00 AM UTC (the default time if you don't set hour/minute):**
```hcl
module "cw_log_retention" {
  source = "./terraform-cw-log-retention"

  function_name      = "cw-log-retention-enforcer"
  retention_days     = 90
  enable_schedule    = true
  schedule_frequency = "daily"
  schedule_hour      = 3
  schedule_minute    = 0
  dry_run_default    = false
}
```

**Weekly, every Sunday at 2:00 AM UTC:**
```hcl
module "cw_log_retention" {
  source = "./terraform-cw-log-retention"

  function_name        = "cw-log-retention-enforcer"
  retention_days       = 90
  enable_schedule      = true
  schedule_frequency   = "weekly"
  schedule_day_of_week = "SUN"
  schedule_hour        = 2
  schedule_minute      = 0
  dry_run_default      = false
}
```

**Need something else entirely** (e.g. twice a week, every 6 hours)? Set
`schedule_expression_override` with a raw EventBridge expression and it takes
priority over `schedule_frequency`/`schedule_hour`/`schedule_minute`/
`schedule_day_of_week`:
```hcl
  schedule_expression_override = "cron(0 */6 * * ? *)"
```

Note: all schedule times are **UTC**, and the module uses `cron(...)`
expressions (not `rate(...)`) so runs happen at a fixed clock time each day/
week rather than drifting relative to whenever you first ran `terraform
apply`.

The resulting schedule expression is available as the `schedule_expression`
output, so you can confirm exactly what was configured:
```bash
terraform output schedule_expression
```

### Deploy
```bash
terraform init
terraform plan
terraform apply
```

### Invoke manually (e.g. for a one-off dry run)
```bash
aws lambda invoke \
  --function-name "$(terraform output -raw lambda_function_name)" \
  --payload '{"retention_days": 90, "dry_run": true}' \
  --cli-binary-format raw-in-base64-out \
  response.json

cat response.json
```

If invoked with no payload at all (e.g. by the EventBridge schedule with
default input, or a bare test event `{}`), the function falls back to the
`retention_days` value baked in via the `DEFAULT_RETENTION_DAYS` environment
variable, and scans all enabled regions.

## Requirements
- Terraform >= 1.5.0
- AWS provider >= 5.0
- `archive` provider >= 2.4.0 (bundled automatically, just needs to be
  allowed to run `terraform init`)

## Notes
- `retention_days` is validated at plan time against CloudWatch Logs'
  accepted values, so an invalid value fails before you ever apply.
- `lambda_timeout` defaults to 900s (the max). For very large accounts this
  may still not be enough for a single invocation — see the "Scaling"
  section in the Lambda's own README for a fan-out/Step Functions approach;
  this module does not currently implement that pattern.
