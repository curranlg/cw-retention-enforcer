"""
CloudWatch Log Group Retention Enforcer
----------------------------------------
Scans CloudWatch Logs log groups and applies a default retention policy
to any log group that currently has no retention set (i.e. "Never expire").

Event parameters:
  retention_days (int, required) - one of CloudWatch Logs' valid retention values
  regions        (list[str] or comma-separated str, optional) - regions to scan.
                    If omitted, all enabled regions in the account are scanned.
  dry_run        (bool, optional, default False) - if True, reports what WOULD
                    be changed without actually calling PutRetentionPolicy.

Example event:
{
  "retention_days": 90,
  "regions": ["us-east-1", "eu-west-1"],
  "dry_run": false
}
"""

import json
import logging
import os

import boto3
from botocore.config import Config

logger = logging.getLogger()
logger.setLevel(logging.INFO)

# Valid values accepted by CloudWatch Logs PutRetentionPolicy
VALID_RETENTION_DAYS = {
    1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545,
    731, 1096, 1827, 2192, 2557, 2922, 3288, 3653,
}

# Retry/backoff config to smooth over CloudWatch Logs API throttling,
# which is common when a region has many log groups.
BOTO_CONFIG = Config(retries={"max_attempts": 10, "mode": "adaptive"})


def get_all_enabled_regions():
    """Return every region enabled for this account (respects opt-in status)."""
    ec2 = boto3.client("ec2", config=BOTO_CONFIG)
    resp = ec2.describe_regions(AllRegions=False)
    return sorted(r["RegionName"] for r in resp["Regions"])


def normalize_regions(raw_regions):
    if not raw_regions:
        return get_all_enabled_regions()
    if isinstance(raw_regions, str):
        return [r.strip() for r in raw_regions.split(",") if r.strip()]
    return list(raw_regions)


def process_region(region, retention_days, dry_run):
    """Find log groups with no retention set in one region and fix them."""
    logs_client = boto3.client("logs", region_name=region, config=BOTO_CONFIG)
    updated, skipped, failed = [], 0, []

    try:
        paginator = logs_client.get_paginator("describe_log_groups")
        for page in paginator.paginate():
            for log_group in page["logGroups"]:
                name = log_group["logGroupName"]

                # If retentionInDays key is present, a retention policy is
                # already set on this log group; leave it untouched.
                if "retentionInDays" in log_group:
                    skipped += 1
                    continue

                if dry_run:
                    updated.append(name)
                    continue

                try:
                    logs_client.put_retention_policy(
                        logGroupName=name, retentionInDays=retention_days
                    )
                    updated.append(name)
                    logger.info(
                        "[%s] Set retention to %d days on %s",
                        region, retention_days, name,
                    )
                except Exception as exc:  # noqa: BLE001 - log and continue
                    logger.error(
                        "[%s] Failed to set retention on %s: %s",
                        region, name, exc,
                    )
                    failed.append({"logGroupName": name, "error": str(exc)})

    except Exception as exc:  # noqa: BLE001 - region-level failure (e.g. no access)
        logger.error("[%s] Failed to list log groups: %s", region, exc)
        failed.append({"region": region, "error": str(exc)})

    return updated, skipped, failed


def lambda_handler(event, context):
    event = event or {}

    # Falls back to the DEFAULT_RETENTION_DAYS environment variable (set by
    # the Terraform module) if not supplied in the event, so the function
    # still has a sensible default when invoked manually with no payload.
    retention_days = event.get("retention_days", os.environ.get("DEFAULT_RETENTION_DAYS"))
    if retention_days is None:
        raise ValueError("'retention_days' is a required parameter")
    retention_days = int(retention_days)
    if retention_days not in VALID_RETENTION_DAYS:
        raise ValueError(
            f"retention_days must be one of {sorted(VALID_RETENTION_DAYS)}, "
            f"got {retention_days}"
        )

    dry_run = bool(event.get("dry_run", False))
    regions = normalize_regions(event.get("regions"))

    logger.info(
        "Starting scan | retention_days=%d dry_run=%s regions=%s",
        retention_days, dry_run, regions,
    )

    results = {}
    total_updated = total_skipped = total_failed = 0

    for region in regions:
        updated, skipped, failed = process_region(region, retention_days, dry_run)
        results[region] = {
            "updated_log_groups": updated,
            "updated_count": len(updated),
            "already_configured_count": skipped,
            "failures": failed,
        }
        total_updated += len(updated)
        total_skipped += skipped
        total_failed += len(failed)

    summary = {
        "retention_days_applied": retention_days,
        "dry_run": dry_run,
        "regions_scanned": regions,
        "total_log_groups_updated": total_updated,
        "total_log_groups_already_configured": total_skipped,
        "total_failures": total_failed,
        "details": results,
    }

    logger.info("Run complete: %s", json.dumps(
        {k: v for k, v in summary.items() if k != "details"}
    ))

    return summary
