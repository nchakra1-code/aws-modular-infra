"""neelc-api: small JSON API behind CloudFront (https://api.neelc.xyz/api/*).

Invoked through a Lambda function URL. Logs go to the CloudWatch log group
configured by Terraform (/aws/lambda/neelc-api).
"""

import json
import logging
from datetime import datetime, timezone

logger = logging.getLogger()
logger.setLevel(logging.INFO)


def _response(status, body):
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json", "Cache-Control": "no-store"},
        "body": json.dumps(body),
    }


def lambda_handler(event, context):
    http = event.get("requestContext", {}).get("http", {})
    method = http.get("method", "GET")
    path = event.get("rawPath", "/")

    logger.info("request method=%s path=%s request_id=%s", method, path, context.aws_request_id)

    # /api/error deliberately logs an ERROR line, to test the CloudWatch alarm.
    if path.rstrip("/").endswith("/error"):
        logger.error("test error requested at path=%s", path)
        return _response(500, {"error": "Test error logged. Check the neelc-api-dev-errors alarm."})

    return _response(200, {
        "message": "Hello from Lambda, Niladri!",
        "method": method,
        "path": path,
        "time": datetime.now(timezone.utc).isoformat(),
        "request_id": context.aws_request_id,
    })
