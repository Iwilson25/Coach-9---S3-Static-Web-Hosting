# Define local variables for consistency and reusability
locals {
  bucket_prefix = "wilson-s3-tf" # Change this to a unique name for your bucket prefix
  domain_name   = "sctp-sandbox.com"
  bucket_name   = "${local.bucket_prefix}.${local.domain_name}"
  
  source_path = "./"

}

#
# Part 1: Create the S3 bucket and allow public access
#

resource "aws_s3_bucket" "static_bucket" {
  # The bucket name must be globally unique. Using a prefix helps ensure this.
  bucket        = local.bucket_name
  force_destroy = true # Allows Terraform to destroy the bucket even if it contains objects
}

# Block public access to the bucket
resource "aws_s3_bucket_public_access_block" "block_public_access" {
  bucket = aws_s3_bucket.static_bucket.id
  # Setting these to false will allow public access to the bucket and its objects
  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}

# Create a policy to allow public read access to the bucket objects
data "aws_iam_policy_document" "allow_public_read" {
  statement {
    principals {
      type        = "AWS"
      identifiers = ["*"]
    }
    actions = [
      "s3:GetObject",
    ]
    resources = [
      "${aws_s3_bucket.static_bucket.arn}/*",
    ]
  }
}

# Attach the policy to the S3 bucket
resource "aws_s3_bucket_policy" "allow_public_access" {
  bucket = aws_s3_bucket.static_bucket.id
  policy = data.aws_iam_policy_document.allow_public_read.json
}

#
# Part 2: Enable static web hosting on your bucket
#

resource "aws_s3_bucket_website_configuration" "website" {
  bucket = aws_s3_bucket.static_bucket.id

  index_document {
    suffix = "index.html"
  }

  error_document {
    key = "error.html"
  }
}

#
# Part 3: Upload the contents into the S3 bucket
#
# Use a for loop with the 'fileset' function to dynamically upload all files.
# The `fileset` function creates a list of all files that match the pattern,
# and we can then iterate over that list.
resource "aws_s3_bucket_object" "all_files" {
  for_each = fileset(local.source_path, "**/*")

  bucket       = aws_s3_bucket.static_bucket.id
  key          = each.value
  source       = "${local.source_path}${each.value}"
  content_type = lookup(
    {
      "html" = "text/html",
      "css"  = "text/css",
      "js"   = "application/javascript",
      "jpg"  = "image/jpeg",
      "png"  = "image/png",
      "svg"  = "image/svg+xml",
      "eot"  = "application/vnd.ms-fontobject",
      "ttf"  = "application/x-font-ttf",
      "woff" = "application/font-woff"
    },
    # Get the file extension and use it as the lookup key.
    # The `split` function handles paths like 'assets/js/main.js' correctly.
    split(".", each.value)[length(split(".", each.value)) - 1],
    "binary/octet-stream" # Fallback if extension is not found
  )
}

#
# Part 4: Set up Route53 record to point to your bucket
#

data "aws_route53_zone" "sctp_zone" {
  name = local.domain_name
}

resource "aws_route53_record" "www" {
  zone_id = data.aws_route53_zone.sctp_zone.zone_id
  name    = local.bucket_prefix # Use the local variable for the subdomain
  type    = "A"

  alias {
    name                   = aws_s3_bucket_website_configuration.website.website_domain
    zone_id                = aws_s3_bucket.static_bucket.hosted_zone_id
    evaluate_target_health = true
  }
}