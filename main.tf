locals {
  # S3 names must be lowercase letters, digits, hyphens; map anything else in the workspace name to "-"
  workspace_slug   = replace(lower(terraform.workspace), "/[^a-z0-9-]/", "-")
  full_bucket_name = "${var.bucket_name}-${local.workspace_slug}"
}

resource "aws_s3_bucket" "site" {
  bucket = local.full_bucket_name

  lifecycle {
    precondition {
      condition     = length(local.full_bucket_name) <= 63
      error_message = "Bucket name '${local.full_bucket_name}' is longer than 63 characters; shorten bucket_name or the workspace name."
    }
  }
}

# The bucket is private: no public access of any kind
resource "aws_s3_bucket_public_access_block" "site" {
  bucket = aws_s3_bucket.site.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

# Update the existing policy in place. Without this, Terraform could delete the
# old policy after creating the new one, leaving the bucket with no policy.
moved {
  from = aws_s3_bucket_policy.public_read
  to   = aws_s3_bucket_policy.vpce_read
}

# Anonymous reads are allowed only through our VPC endpoint (used by nginx)
resource "aws_s3_bucket_policy" "vpce_read" {
  bucket = aws_s3_bucket.site.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "ReadThroughVpcEndpoint"
      Effect    = "Allow"
      Principal = "*"
      Action    = "s3:GetObject"
      Resource  = "${aws_s3_bucket.site.arn}/*"
      Condition = {
        StringEquals = { "aws:SourceVpce" = aws_vpc_endpoint.s3.id }
      }
    }]
  })

  depends_on = [aws_s3_bucket_public_access_block.site]
}

resource "aws_s3_object" "index" {
  bucket       = aws_s3_bucket.site.id
  key          = "index.html"
  source       = "${path.module}/index.html"
  etag         = filemd5("${path.module}/index.html")
  content_type = "text/html"
}
