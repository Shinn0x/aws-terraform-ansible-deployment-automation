# Allow EC2 instances to assume the role
data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    effect = "Allow"

    actions = [
      "sts:AssumeRole"
    ]

    principals {
      type = "Service"

      identifiers = [
        "ec2.amazonaws.com"
      ]
    }
  }
}

# Create the IAM role for the EC2 instance
resource "aws_iam_role" "ec2" {
  name               = "${var.name}-role${var.name_suffix}"
  description        = "EC2 web server role: AWS Systems Manager and the CloudWatch agent"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json
}

# Attach the AWS managed policy for Systems Manager
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Attach the AWS managed policy for the CloudWatch agent, so it can send the
# nginx logs. An AWS managed policy, so CI can attach only these two policies
# and never writes the role's permissions itself.
resource "aws_iam_role_policy_attachment" "cloudwatch_agent" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

# Create the instance profile so EC2 can use the role
resource "aws_iam_instance_profile" "ec2" {
  name = "${var.name}-profile${var.name_suffix}"
  role = aws_iam_role.ec2.name
}
