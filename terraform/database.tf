resource "aws_db_subnet_group" "main" {
  name       = "portfolio-db-subnet-group"
  subnet_ids = [aws_subnet.private.id, aws_subnet.private_b.id]

  tags = {
    Name = "portfolio-db-subnet-group"
  }
}

resource "aws_security_group" "db" {
  name        = "portfolio-db-sg"
  description = "DB tier: allow MySQL only from the web tier"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "MySQL from web tier"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.web.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "portfolio-db-sg" }
}


resource "aws_db_instance" "main" {
  identifier             = "portfolio-db"
  engine                 = "mysql"
  engine_version         = "8.0"
  instance_class         = "db.t3.micro"          # smallest/cheapest tier
  allocated_storage      = 20                       # GB (20 is the free-tier amount)

  db_name                = "portfolioapp"
  username               = "admin"
  password               = var.db_password          # comes from a variable — NEVER hardcoded

  db_subnet_group_name   = aws_db_subnet_group.main.name   # the subnet group you built
  vpc_security_group_ids = [aws_security_group.db.id]   # the DB security group you built

  skip_final_snapshot    = true                     # don't make a backup on destroy (fine for a test DB)
  publicly_accessible    = false                    # the DB must NOT be reachable from the internet

  tags = { Name = "portfolio-db" }
}