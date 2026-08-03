data "aws_caller_identity" "current" {}

locals {
  # If specific regions were supplied, scope IAM resource ARNs to just
  # those regions. Otherwise fall back to a wildcard region so the function
  # can operate against whatever regions it discovers at runtime.
  scoped_regions = length(var.regions) > 0 ? var.regions : ["*"]

  log_group_resource_arns = [
    for region in local.scoped_regions :
    "arn:aws:logs:${region}:${data.aws_caller_identity.current.account_id}:log-group:*"
  ]
}

data "aws_iam_policy_document" "assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "${var.function_name}-role"
  assume_role_policy = data.aws_iam_policy_document.assume_role.json
  tags               = var.tags
}

data "aws_iam_policy_document" "permissions" {
  # Required to discover the list of enabled regions when no explicit
  # region list is supplied. This action does not support resource-level
  # scoping, so it must use "*".
  statement {
    sid       = "DescribeRegions"
    effect    = "Allow"
    actions   = ["ec2:DescribeRegions"]
    resources = ["*"]
  }

  # Core permissions: read log group config and set retention policy.
  # Scoped to the target regions (or all regions if none specified) rather
  # than a blanket "*" resource.
  statement {
    sid    = "ManageLogGroupRetention"
    effect = "Allow"
    actions = [
      "logs:DescribeLogGroups",
      "logs:PutRetentionPolicy",
    ]
    resources = local.log_group_resource_arns
  }

  # Permissions for the function's own logging, scoped to its own log
  # group only. CreateLogGroup is intentionally omitted since the log
  # group is created by Terraform below.
  statement {
    sid    = "LambdaOwnLogging"
    effect = "Allow"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]
    resources = [
      "${aws_cloudwatch_log_group.lambda.arn}:*",
    ]
  }
}

resource "aws_iam_role_policy" "this" {
  name   = "${var.function_name}-policy"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.permissions.json
}
