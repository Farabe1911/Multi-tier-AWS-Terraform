# Look up the latest Amazon Linux 2023 AMI so we don't hardcode an image ID
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
}

# Web security group: SSH from MY ip only, HTTP from anywhere
resource "aws_security_group" "web" {
  name        = "portfolio-web-sg"
  description = "Web tier: SSH from my IP, HTTP from anywhere"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "SSH from my IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "HTTP from anywhere"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "portfolio-web-sg" }
}

# The web server
resource "aws_instance" "web" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.web.id]
  key_name               = var.key_name
  iam_instance_profile   = aws_iam_instance_profile.ec2_profile.name

  # Install and start a tiny web page on first boot
  user_data = <<-EOF
    #!/bin/bash
    dnf -y install httpd
    systemctl enable --now httpd
    echo "<h1>Portfolio app is running on EC2</h1>" > /var/www/html/index.html
  EOF

  tags = { Name = "portfolio-web" }
}