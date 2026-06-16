resource "aws_s3_bucket" "assets" {
  bucket = "portfolio-app-assets-tasni-281414431415"

  tags = {
    Name = "portfolio-app-assets"
  }
}

resource "aws_s3_bucket_public_access_block" "assets" {
  bucket = aws_s3_bucket.assets.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}