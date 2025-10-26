resource "aws_s3_bucket" "my_bad_s3_bucket" {
  bucket = "my-public-bucket-3"
  acl    = "private"
}
