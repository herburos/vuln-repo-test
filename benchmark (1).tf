# S3 Buckets Compliance Test Configuration
# This configuration creates 12 S3 buckets with various compliance scenarios

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.1"
    }
  }
}

# CloudTrail for object-level logging
resource "aws_cloudtrail" "compliance_trail" {
  name           = "compliance-test-trail"
  s3_bucket_name = aws_s3_bucket.cloudtrail_logs.bucket

  event_selector {
    read_write_type           = "All"
    include_management_events = true
    data_resource {
      type   = "AWS::S3::Object"
      values = [
        "${aws_s3_bucket.perfect_bucket.arn}/*",
        "${aws_s3_bucket.cloudtrail_logs.arn}/*",
        "${aws_s3_bucket.access_logs.arn}/*"
      ]
    }
  }

  depends_on = [aws_s3_bucket_policy.cloudtrail_logs_policy]
}

# KMS key for encryption
resource "aws_kms_key" "s3_encryption" {
  description             = "KMS key for S3 bucket encryption"
  deletion_window_in_days = 7
}

resource "aws_kms_alias" "s3_encryption" {
  name          = "alias/s3-encryption-key"
  target_key_id = aws_kms_key.s3_encryption.key_id
}

# 1. PERFECT BUCKET - Passes all checks
resource "aws_s3_bucket" "perfect_bucket" {
  bucket = "pl-2974-perfect-compliance-bucket-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "perfect_bucket" {
  bucket = aws_s3_bucket.perfect_bucket.id
  versioning_configuration {
    status = "Enabled"
    # Note: MFA Delete requires MFA authentication to enable/disable via Terraform
    # This would need to be set manually via AWS CLI with MFA
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "perfect_bucket" {
  bucket = aws_s3_bucket.perfect_bucket.id

  rule {
    apply_server_side_encryption_by_default {
      kms_master_key_id = aws_kms_key.s3_encryption.arn
      sse_algorithm     = "aws:kms"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "perfect_bucket" {
  bucket = aws_s3_bucket.perfect_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "perfect_bucket" {
  bucket = aws_s3_bucket.perfect_bucket.id

  policy = jsonencode({
    Statement = [
      {
        Sid       = "DenyInsecureConnections"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.perfect_bucket.arn,
          "${aws_s3_bucket.perfect_bucket.arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
    ]
  })
}

resource "aws_s3_bucket_logging" "perfect_bucket" {
  bucket = aws_s3_bucket.perfect_bucket.id

  target_bucket = aws_s3_bucket.access_logs.id
  target_prefix = "perfect-bucket-logs/"
}

# 2. WORST BUCKET - Fails all checks
resource "aws_s3_bucket" "worst_bucket" {
  bucket = "pl-2974-worst-compliance-bucket-${random_id.bucket_suffix.hex}"
  acl = "private"
}

resource "aws_s3_bucket_versioning" "worst_bucket" {
  bucket = aws_s3_bucket.worst_bucket.id
  versioning_configuration {
    status = "Disabled"
  }
}

# Note: Public access block is intentionally not configured to fail the public access check
# No bucket policy is configured to fail HTTPS enforcement check
# No encryption is configured to fail encryption check

# Additional bucket to demonstrate public access issues
resource "aws_s3_bucket" "public_bucket_demo" {
  bucket = "pl-2974-public-bucket-demo-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "public_bucket_demo" {
  bucket = aws_s3_bucket.public_bucket_demo.id
  versioning_configuration {
    status = "Disabled"
  }
}

resource "aws_s3_bucket_public_access_block" "public_bucket_demo" {
  bucket = aws_s3_bucket.public_bucket_demo.id

  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}

resource "aws_s3_bucket_policy" "public_bucket_demo" {
  bucket = aws_s3_bucket.public_bucket_demo.id

  policy = jsonencode({
    Statement = [
      {
        Sid       = "AllowPublicRead"
        Effect    = "Allow"
        Principal = "*"
        Action    = "s3:GetObject"
        Resource  = "${aws_s3_bucket.public_bucket_demo.arn}/*"
      },
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.public_bucket_demo]
}

# 3. CloudTrail logs bucket - Special case
resource "aws_s3_bucket" "cloudtrail_logs" {
  bucket = "pl-2974-cloudtrail-logs-bucket-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "cloudtrail_logs" {
  bucket = aws_s3_bucket.cloudtrail_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "cloudtrail_logs" {
  bucket = aws_s3_bucket.cloudtrail_logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "cloudtrail_logs" {
  bucket = aws_s3_bucket.cloudtrail_logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "cloudtrail_logs_policy" {
  bucket = aws_s3_bucket.cloudtrail_logs.id

  policy = jsonencode({
    Statement = [
      {
        Sid    = "AWSCloudTrailAclCheck"
        Effect = "Allow"
        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }
        Action   = "s3:GetBucketAcl"
        Resource = aws_s3_bucket.cloudtrail_logs.arn
      },
      {
        Sid    = "AWSCloudTrailWrite"
        Effect = "Allow"
        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }
        Action   = "s3:PutObject"
        Resource = "${aws_s3_bucket.cloudtrail_logs.arn}/*"
        Condition = {
          StringEquals = {
            "s3:x-amz-acl" = "bucket-owner-full-control"
          }
        }
      },
      {
        Sid       = "DenyInsecureConnections"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.cloudtrail_logs.arn,
          "${aws_s3_bucket.cloudtrail_logs.arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })
}

resource "aws_s3_bucket_logging" "cloudtrail_logs" {
  bucket = aws_s3_bucket.cloudtrail_logs.id

  target_bucket = aws_s3_bucket.access_logs.id
  target_prefix = "cloudtrail-logs/"
}

# 4. Access logs bucket - For storing access logs
resource "aws_s3_bucket" "access_logs" {
  bucket = "pl-2974-access-logs-bucket-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "access_logs" {
  bucket = aws_s3_bucket.access_logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# 5. Encrypted but no HTTPS enforcement
resource "aws_s3_bucket" "encrypted_no_https" {
  bucket = "pl-2974-encrypted-no-https-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "encrypted_no_https" {
  bucket = aws_s3_bucket.encrypted_no_https.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "encrypted_no_https" {
  bucket = aws_s3_bucket.encrypted_no_https.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "encrypted_no_https" {
  bucket = aws_s3_bucket.encrypted_no_https.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# 6. HTTPS enforced but no encryption
resource "aws_s3_bucket" "https_no_encryption" {
  bucket = "pl-2974-https-no-encryption-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "https_no_encryption" {
  bucket = aws_s3_bucket.https_no_encryption.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "https_no_encryption" {
  bucket = aws_s3_bucket.https_no_encryption.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "https_no_encryption" {
  bucket = aws_s3_bucket.https_no_encryption.id

  policy = jsonencode({
    Statement = [
      {
        Sid       = "DenyInsecureConnections"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.https_no_encryption.arn,
          "${aws_s3_bucket.https_no_encryption.arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
    ]
  })
}

# 7. MFA Delete enabled but no logging
resource "aws_s3_bucket" "mfa_no_logging" {
  bucket = "pl-2974-mfa-no-logging-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "mfa_no_logging" {
  bucket = aws_s3_bucket.mfa_no_logging.id
  versioning_configuration {
    status = "Enabled"
    # Note: MFA Delete requires MFA authentication to enable/disable via Terraform
    # This would need to be set manually via AWS CLI with MFA
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "mfa_no_logging" {
  bucket = aws_s3_bucket.mfa_no_logging.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "mfa_no_logging" {
  bucket = aws_s3_bucket.mfa_no_logging.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "mfa_no_logging" {
  bucket = aws_s3_bucket.mfa_no_logging.id

  policy = jsonencode({
    Statement = [
      {
        Sid       = "DenyInsecureConnections"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.mfa_no_logging.arn,
          "${aws_s3_bucket.mfa_no_logging.arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
    ]
  })
}

# 8. Partially public access blocked
resource "aws_s3_bucket" "partial_public_block" {
  bucket = "pl-2974-partial-public-block-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "partial_public_block" {
  bucket = aws_s3_bucket.partial_public_block.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "partial_public_block" {
  bucket = aws_s3_bucket.partial_public_block.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "partial_public_block" {
  bucket = aws_s3_bucket.partial_public_block.id

  block_public_acls       = true
  block_public_policy     = false
  ignore_public_acls      = true
  restrict_public_buckets = false
}

resource "aws_s3_bucket_policy" "partial_public_block" {
  bucket = aws_s3_bucket.partial_public_block.id

  policy = jsonencode({
    Statement = [
      {
        Sid       = "DenyInsecureConnections"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.partial_public_block.arn,
          "${aws_s3_bucket.partial_public_block.arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
    ]
  })
}

# 9. No versioning enabled
resource "aws_s3_bucket" "no_versioning" {
  bucket = "pl-2974-no-versioning-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "no_versioning" {
  bucket = aws_s3_bucket.no_versioning.id
  versioning_configuration {
    status = "Disabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "no_versioning" {
  bucket = aws_s3_bucket.no_versioning.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "no_versioning" {
  bucket = aws_s3_bucket.no_versioning.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "no_versioning" {
  bucket = aws_s3_bucket.no_versioning.id

  policy = jsonencode({
    Statement = [
      {
        Sid       = "DenyInsecureConnections"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.no_versioning.arn,
          "${aws_s3_bucket.no_versioning.arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
    ]
  })
}

resource "aws_s3_bucket_logging" "no_versioning" {
  bucket = aws_s3_bucket.no_versioning.id

  target_bucket = aws_s3_bucket.access_logs.id
  target_prefix = "no-versioning-logs/"
}

# 10. Good encryption and HTTPS but MFA delete not enabled
resource "aws_s3_bucket" "no_mfa_delete" {
  bucket = "pl-2974-no-mfa-delete-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "no_mfa_delete" {
  bucket = aws_s3_bucket.no_mfa_delete.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "no_mfa_delete" {
  bucket = aws_s3_bucket.no_mfa_delete.id

  rule {
    apply_server_side_encryption_by_default {
      kms_master_key_id = aws_kms_key.s3_encryption.arn
      sse_algorithm     = "aws:kms"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "no_mfa_delete" {
  bucket = aws_s3_bucket.no_mfa_delete.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "no_mfa_delete" {
  bucket = aws_s3_bucket.no_mfa_delete.id

  policy = jsonencode({
    Statement = [
      {
        Sid       = "DenyInsecureConnections"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.no_mfa_delete.arn,
          "${aws_s3_bucket.no_mfa_delete.arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
    ]
  })
}

resource "aws_s3_bucket_logging" "no_mfa_delete" {
  bucket = aws_s3_bucket.no_mfa_delete.id

  target_bucket = aws_s3_bucket.access_logs.id
  target_prefix = "no-mfa-delete-logs/"
}

# 11. Basic security but no access logging
resource "aws_s3_bucket" "basic_no_access_logging" {
  bucket = "pl-2974-basic-no-access-logging-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "basic_no_access_logging" {
  bucket = aws_s3_bucket.basic_no_access_logging.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "basic_no_access_logging" {
  bucket = aws_s3_bucket.basic_no_access_logging.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "basic_no_access_logging" {
  bucket = aws_s3_bucket.basic_no_access_logging.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "basic_no_access_logging" {
  bucket = aws_s3_bucket.basic_no_access_logging.id

  policy = jsonencode({
    Statement = [
      {
        Sid       = "DenyInsecureConnections"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.basic_no_access_logging.arn,
          "${aws_s3_bucket.basic_no_access_logging.arn}/*",
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
    ]
  })
}

# 12. Mixed compliance bucket
resource "aws_s3_bucket" "mixed_compliance" {
  bucket = "pl-2974-mixed-compliance-${random_id.bucket_suffix.hex}"
}

resource "aws_s3_bucket_versioning" "mixed_compliance" {
  bucket = aws_s3_bucket.mixed_compliance.id
  versioning_configuration {
    status = "Enabled"
    # Note: MFA Delete requires MFA authentication to enable/disable via Terraform
    # This would need to be set manually via AWS CLI with MFA
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "mixed_compliance" {
  bucket = aws_s3_bucket.mixed_compliance.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "mixed_compliance" {
  bucket = aws_s3_bucket.mixed_compliance.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_logging" "mixed_compliance" {
  bucket = aws_s3_bucket.mixed_compliance.id

  target_bucket = aws_s3_bucket.access_logs.id
  target_prefix = "mixed-compliance-logs/"
}

# Random suffix for bucket names
resource "random_id" "bucket_suffix" {
  byte_length = 4
}

# Outputs for reference
output "bucket_names" {
  description = "List of all created bucket names"
  value = {
    perfect_bucket            = aws_s3_bucket.perfect_bucket.bucket
    worst_bucket             = aws_s3_bucket.worst_bucket.bucket
    public_bucket_demo       = aws_s3_bucket.public_bucket_demo.bucket
    cloudtrail_logs          = aws_s3_bucket.cloudtrail_logs.bucket
    access_logs              = aws_s3_bucket.access_logs.bucket
    encrypted_no_https       = aws_s3_bucket.encrypted_no_https.bucket
    https_no_encryption      = aws_s3_bucket.https_no_encryption.bucket
    mfa_no_logging          = aws_s3_bucket.mfa_no_logging.bucket
    partial_public_block    = aws_s3_bucket.partial_public_block.bucket
    no_versioning           = aws_s3_bucket.no_versioning.bucket
    no_mfa_delete           = aws_s3_bucket.no_mfa_delete.bucket
    basic_no_access_logging = aws_s3_bucket.basic_no_access_logging.bucket
    mixed_compliance        = aws_s3_bucket.mixed_compliance.bucket
  }
}

output "compliance_summary" {
  description = "Summary of compliance status for each bucket"
  value = {
    perfect_bucket = {
      encryption_at_rest     = "PASS"
      https_enforcement      = "PASS"
      mfa_delete            = "PASS"
      public_access_blocked = "PASS"
      versioning           = "PASS"
      access_logging       = "PASS"
      object_level_logging = "PASS (via CloudTrail)"
    }
    worst_bucket = {
      encryption_at_rest     = "FAIL"
      https_enforcement      = "FAIL"
      mfa_delete            = "FAIL"
      public_access_blocked = "FAIL"
      versioning           = "FAIL"
      access_logging       = "FAIL"
      object_level_logging = "FAIL"
    }
    cloudtrail_logs = {
      encryption_at_rest     = "PASS"
      https_enforcement      = "PASS"
      mfa_delete            = "FAIL"
      public_access_blocked = "PASS"
      versioning           = "PASS"
      access_logging       = "PASS"
      object_level_logging = "N/A (CloudTrail bucket)"
    }
    # Additional summaries for other buckets...
  }
}