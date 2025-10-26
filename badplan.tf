# Create a new file named badplan.tf
resource "aws_s3_bucket" "a_very_bad_s3_bucket" {
  bucket = "my-public-bucket-4"
  acl    = "private"
}
#test
