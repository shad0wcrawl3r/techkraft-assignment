#!/usr/bin/env python3

import argparse
import json
import logging
from datetime import datetime, timedelta, timezone
from typing import Any, List, Dict

import boto3
from botocore.exceptions import (
    ClientError,
    EndpointConnectionError,
    NoCredentialsError,
)

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
)
logger = logging.getLogger("aws_monitor")

CONFIG_FILE = "config.json"

try:
    with open(CONFIG_FILE, encoding="utf-8") as f:
        config = json.load(f)
except FileNotFoundError:
    logger.warning("File %s not found; using default config", CONFIG_FILE)
    config = {
        "alert_threshold": 80,
        "notification_email": "ops@techkraft.com",
        "regions": ["us-east-1", "us-west-2"],
    }
except json.JSONDecodeError as e:
    logger.error("Config %s is invalid JSON: %s", CONFIG_FILE, e)
    raise


def get_running_instances(ec2: Any) -> List[Dict[str, str]]:
    instances: list[Dict[str, str]] = []
    try:
        paginator = ec2.get_paginator("describe_instances")
        for page in paginator.paginate(
            Filters=[{"Name": "instance-state-name", "Values": ["running"]}]
        ):
            for reservation in page["Reservations"]:
                for inst in reservation["Instances"]:
                    name = next(
                        (
                            t["Value"]
                            for t in inst.get("Tags", [])
                            if t["Key"] == "Name"
                        ),
                        "<no-name>",
                    )
                    instances.append(
                        {
                            "instance_id": inst["InstanceId"],
                            "name": name,
                            "instance_type": inst["InstanceType"],
                        }
                    )
    except (ClientError, EndpointConnectionError) as exc:
        logger.error("Failed to describe instances: %s", exc)
        raise
    return instances


def get_cpu_stats(cw: Any, instance_id: str) -> Dict[str, float | None]:
    end = datetime.now(timezone.utc)
    start = end - timedelta(hours=1)
    try:
        resp = cw.get_metric_statistics(
            Namespace="AWS/EC2",
            MetricName="CPUUtilization",
            Dimensions=[{"Name": "InstanceId", "Value": instance_id}],
            StartTime=start,
            EndTime=end,
            Period=300,
            Statistics=["Average", "Minimum", "Maximum"],
        )
    except Exception as exc:
        logger.error("CloudWatch query failed for %s: %s", instance_id, exc)
        return {"avg": None, "min": None, "max": None}

    points = resp.get("Datapoints", [])
    if not points:
        return {"avg": None, "min": None, "max": None}

    avg = round(sum(p["Average"] for p in points) / len(points), 2)
    return {
        "avg": avg,
        "min": round(min(p["Minimum"] for p in points), 2),
        "max": round(max(p["Maximum"] for p in points), 2),
    }


def build_report(region: str, threshold: float) -> Dict[str, Any]:
    session = boto3.session.Session(region_name=region)
    ec2 = session.client("ec2")
    cw = session.client("cloudwatch")

    report: Dict[str, Any] = {
        "region": region,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "threshold": threshold,
        "instances": [],
        "alerts": [],
    }

    for inst in get_running_instances(ec2):
        stats = get_cpu_stats(cw, inst["instance_id"])
        report["instances"].append({**inst, "cpu": stats})
        if stats["avg"] is not None and stats["avg"] > threshold:
            report["alerts"].append(
                {
                    "instance_id": inst["instance_id"],
                    "name": inst["name"],
                    "avg_cpu": stats["avg"],
                }
            )
            logger.warning(
                "ALERT: %s (%s) avg CPU %.2f%% > %.0f%%",
                inst["instance_id"],
                inst["name"],
                stats["avg"],
                threshold,
            )
    return report


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description="EC2 CPU monitor")
    p.add_argument("--region", help="AWS region (overrides config)")
    p.add_argument(
        "--threshold", type=float, help="Alert threshold percent (overrides config)"
    )
    p.add_argument("--output", default="ec2_report.json", help="Output JSON path")
    p.add_argument("--config", default=CONFIG_FILE, help="Path to config.json")
    return p.parse_args()


def main() -> int:
    args = parse_args()
    # defaults not really needed here, but is a better practise
    threshold = config.get("alert_threshold", 80)
    regions = config.get("regions", ["us-east-1"])
    if args.threshold is not None:
        threshold = args.threshold
    if args.region is not None:
        regions = [args.region]

    reports: list[Dict[str, Any]] = []
    try:
        for region in regions:
            logger.info("Scanning region %s (threshold %.0f%%)", region, threshold)
            reports.append(build_report(region, threshold))
    except NoCredentialsError:
        logger.error(
            "No AWS credentials found. Configure via env, profile, or instance role."
        )
        return 2
    except Exception as exc:
        logger.error("error: %s", exc)
        return 3

    with open(args.output, "w", encoding="utf-8") as fh:
        json.dump(reports, fh, indent=2)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())  # if we get any value other than 0, its a failure.
