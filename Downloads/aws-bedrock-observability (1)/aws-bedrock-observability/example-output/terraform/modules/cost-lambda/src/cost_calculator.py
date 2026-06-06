import json
import boto3
import gzip
import os
import logging
from datetime import datetime, timezone

logger = logging.getLogger()
logger.setLevel(logging.INFO)

cloudwatch = boto3.client('cloudwatch')
s3 = boto3.client('s3')

# Bedrock pricing per 1000 tokens (input/output)
# Update this dict when AWS releases new models or adjusts pricing
BEDROCK_PRICING = {
    "anthropic.claude-3-5-sonnet-20241022-v2:0": {"input": 0.003,   "output": 0.015},
    "anthropic.claude-3-5-haiku-20241022-v1:0":  {"input": 0.0008,  "output": 0.004},
    "anthropic.claude-3-opus-20240229-v1:0":      {"input": 0.015,   "output": 0.075},
    "anthropic.claude-3-sonnet-20240229-v1:0":    {"input": 0.003,   "output": 0.015},
    "anthropic.claude-3-haiku-20240307-v1:0":     {"input": 0.00025, "output": 0.00125},
    "amazon.titan-embed-text-v2:0":               {"input": 0.00002, "output": 0.0},
    "amazon.titan-text-express-v1":               {"input": 0.0008,  "output": 0.0016},
    "meta.llama3-70b-instruct-v1:0":              {"input": 0.00265, "output": 0.0035},
    "meta.llama3-8b-instruct-v1:0":               {"input": 0.0003,  "output": 0.0006},
    "mistral.mistral-large-2402-v1:0":            {"input": 0.004,   "output": 0.012},
}

NAMESPACE = "Custom/BedrockObservability"


def calculate_cost(model_id, input_tokens, output_tokens):
    pricing = BEDROCK_PRICING.get(model_id, {"input": 0.0, "output": 0.0})
    input_cost  = (input_tokens  / 1000) * pricing["input"]
    output_cost = (output_tokens / 1000) * pricing["output"]
    return round(input_cost + output_cost, 8)


def handler(event, context):
    total_records = 0
    total_cost    = 0.0

    for record in event.get('Records', []):
        bucket = record['s3']['bucket']['name']
        key    = record['s3']['object']['key']
        logger.info(f"Processing s3://{bucket}/{key}")

        try:
            count, cost = process_log_file(bucket, key)
            total_records += count
            total_cost    += cost
        except Exception as e:
            logger.error(f"Failed to process {key}: {e}", exc_info=True)

    logger.info(f"Done — {total_records} records, estimated cost ${total_cost:.6f}")
    return {"records_processed": total_records, "estimated_cost_usd": total_cost}


def process_log_file(bucket, key):
    response = s3.get_object(Bucket=bucket, Key=key)
    body = response['Body'].read()

    if key.endswith('.gz'):
        body = gzip.decompress(body)

    metric_data  = []
    total_cost   = 0.0
    record_count = 0

    for line in body.decode('utf-8').splitlines():
        line = line.strip()
        if not line:
            continue

        try:
            rec = json.loads(line)
        except json.JSONDecodeError:
            continue

        model_id      = rec.get('modelId', 'unknown')
        input_tokens  = int(rec.get('inputTokenCount',  0))
        output_tokens = int(rec.get('outputTokenCount', 0))
        metadata      = rec.get('requestMetadata', {})

        app_name  = metadata.get('ApplicationName', 'untagged')
        team_name = metadata.get('TeamName',        'untagged')
        env       = metadata.get('Environment',     'untagged')

        cost = calculate_cost(model_id, input_tokens, output_tokens)
        total_cost   += cost
        record_count += 1

        dimensions = [
            {'Name': 'ModelId',          'Value': model_id},
            {'Name': 'ApplicationName',  'Value': app_name},
            {'Name': 'TeamName',         'Value': team_name},
            {'Name': 'Environment',      'Value': env},
        ]

        metric_data.append({
            'MetricName': 'BedrockEstimatedCostUSD',
            'Value':      float(cost),
            'Unit':       'None',
            'Timestamp':  datetime.now(timezone.utc),
            'Dimensions': dimensions,
        })

    # Publish in batches of 20 (CloudWatch API limit)
    for i in range(0, len(metric_data), 20):
        batch = metric_data[i:i+20]
        if batch:
            try:
                cloudwatch.put_metric_data(
                    Namespace=NAMESPACE,
                    MetricData=batch
                )
            except Exception as e:
                logger.error(f"Failed to publish metrics batch {i//20}: {e}")

    logger.info(f"Published {record_count} cost metrics from {key}")
    return record_count, total_cost
