# Trust policy: lets EC2 assume this role
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ec2_role" {
  name               = "portfolio-ec2-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
  tags = { Name = "portfolio-ec2-role" }
}

 #Least-privilege: read-only S3 + CloudWatch agent permissions (AWS-managed policies)

resource "aws_iam_role_policy_attachment" "s3_read" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess"
}


resource "aws_iam_role_policy_attachment" "cw_agent" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

# Instance profile = the wrapper that lets an EC2 instance wear the role
resource "aws_iam_instance_profile" "ec2_profile" {
  name = "portfolio-ec2-profile"
  role = aws_iam_role.ec2_role.name
}
