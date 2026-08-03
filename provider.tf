provider "aws" {
  region = var.aws_region

  # Optional: uncomment and set if you use a named profile instead of
  # environment variables / SSO / instance role.
  # profile = "your-profile-name"
}
