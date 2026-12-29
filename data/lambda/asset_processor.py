"""Logs the name of every file uploaded to the assets bucket."""

from urllib.parse import unquote_plus


def handler(event, context):
    # Normally one record per event, but S3 sends a list, so handle them all.
    for record in event["Records"]:
        # S3 encodes the name: "my photo.jpg" arrives as "my+photo.jpg".
        filename = unquote_plus(record["s3"]["object"]["key"])

        # Lambda sends anything printed to CloudWatch Logs.
        print(f"Image received: {filename}")
