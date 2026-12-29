# --- Product image uploads: S3 -> Lambda -> CloudWatch Logs ----------------
#
#   upload a file --> S3 bucket --event--> Lambda --prints--> CloudWatch Logs
#
# Two permissions make this work, and they are easy to mix up:
#   - aws_lambda_permission (on the function): WHO may start it. S3.
#   - the execution role: WHAT it may do once running. Read uploads, write logs.
#
# It lives in data/ so that uploads are kept when the cluster is stopped.

data "aws_caller_identity" "current" {}

# --- The bucket ------------------------------------------------------------

resource "aws_s3_bucket" "assets" {
  bucket = "bedrock-assets-alt-soe-tin-026-0324"
}

# Stops anyone making the bucket or its files public, even by mistake.
resource "aws_s3_bucket_public_access_block" "assets" {
  bucket                  = aws_s3_bucket.assets.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# --- What the function may do ----------------------------------------------

# Lambda would create this by itself, but would then keep logs forever and
# leave them behind after a destroy. Creating it here controls both, and means
# the function doesn't need permission to create log groups.
resource "aws_cloudwatch_log_group" "asset_processor" {
  name              = "/aws/lambda/bedrock-asset-processor"
  retention_in_days = 7
}

resource "aws_iam_role" "asset_processor" {
  name        = "bedrock-asset-processor"
  description = "What the asset processor function may do"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "asset_processor" {
  name = "read-uploads-write-logs"
  role = aws_iam_role.asset_processor.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # The file name comes with the event, so today's code doesn't use
        # this. The project brief asks for it, and resizing images would
        # need it. There is no PutObject: writing here would cause a loop.
        Sid      = "ReadUploads"
        Effect   = "Allow"
        Action   = "s3:GetObject"
        Resource = "${aws_s3_bucket.assets.arn}/*"
      },
      {
        Sid      = "WriteLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.asset_processor.arn}:*"
      },
    ]
  })
}

# --- The function ----------------------------------------------------------

# Lambda needs the code as a zip. It is rebuilt on every plan, so it isn't
# committed. The fixed file mode gives the same zip on Windows and Linux.
data "archive_file" "asset_processor" {
  type             = "zip"
  source_file      = "${path.module}/lambda/asset_processor.py"
  output_path      = "${path.module}/lambda/asset_processor.zip"
  output_file_mode = "0644"
}

resource "aws_lambda_function" "asset_processor" {
  function_name = "bedrock-asset-processor"
  role          = aws_iam_role.asset_processor.arn
  runtime       = "python3.13"
  handler       = "asset_processor.handler" # file name . function name
  timeout       = 10
  memory_size   = 128

  filename = data.archive_file.asset_processor.output_path
  # Changes when the code changes. Without it, Terraform would only look at
  # the zip's path and never deploy new code.
  source_code_hash = data.archive_file.asset_processor.output_base64sha256

  # Otherwise the first run could create the log group before Terraform does.
  depends_on = [aws_cloudwatch_log_group.asset_processor]
}

# --- Who may start it ------------------------------------------------------

# Only S3, only for our bucket, and only while the bucket is in our account.
# Bucket names can be reused by anyone once deleted, so the name isn't enough.
resource "aws_lambda_permission" "allow_s3" {
  statement_id   = "AllowAssetsBucket"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.asset_processor.function_name
  principal      = "s3.amazonaws.com"
  source_arn     = aws_s3_bucket.assets.arn
  source_account = data.aws_caller_identity.current.account_id
}

# S3 tests that it may start the function before it accepts this, so the
# permission must exist first. Nothing here refers to the permission, so
# Terraform can't work out the order without depends_on.
resource "aws_s3_bucket_notification" "assets" {
  bucket = aws_s3_bucket.assets.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.asset_processor.arn
    events              = ["s3:ObjectCreated:*"]
  }

  depends_on = [aws_lambda_permission.allow_s3]
}

output "assets_bucket_name" {
  value = aws_s3_bucket.assets.bucket
}
