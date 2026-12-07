data "aws_ssm_parameter" "ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}
data "aws_availability_zones" "available" {
  state = "available"
}
resource "aws_vpc" "main" {
  cidr_block           = "10.42.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = var.project_name }
}
resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.42.1.0/24"
  availability_zone = data.aws_availability_zones.available.names[0]
  tags              = { Name = "${var.project_name}-public" }
}
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = var.project_name }
}
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
  tags = { Name = var.project_name }
}
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}
resource "aws_security_group" "web" {
  name_prefix = "${var.project_name}-"
  vpc_id      = aws_vpc.main.id
  dynamic "ingress" {
    for_each = var.domain == "" ? [80] : [80, 443]
    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = var.project_name }
}
resource "aws_iam_role" "ssm" {
  name_prefix = "${var.project_name}-"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ec2.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}
resource "aws_iam_instance_profile" "main" {
  name_prefix = "${var.project_name}-"
  role        = aws_iam_role.ssm.name
}
resource "aws_eip" "web" {
  domain = "vpc"
  tags   = { Name = var.project_name }
}
locals {
  url = var.domain == "" ? "http://${aws_eip.web.public_ip}" : "https://${var.domain}"
}
resource "aws_instance" "web" {
  ami                    = data.aws_ssm_parameter.ami.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = aws_iam_instance_profile.main.name
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = var.disk_size
    tags        = { Name = var.project_name }
  }
  user_data_base64 = base64gzip(join("\n", [
    "#!/bin/bash", "set -euo pipefail", "umask 077", "mkdir -p /opt/ghost",
    "echo '${filebase64("${path.module}/../docker/compose.yml")}' | base64 -d > /opt/ghost/compose.yml",
    "printf '%s\\n' 'PUBLIC_URL=${local.url}' 'SITE_ADDRESS=${var.domain == "" ? ":80" : var.domain}' > /opt/ghost/public.env",
    "echo '${filebase64("${path.module}/../scripts/bootstrap.sh")}' | base64 -d > /opt/ghost/bootstrap.sh",
    "bash /opt/ghost/bootstrap.sh"
  ]))
  lifecycle {
    ignore_changes = [ami]
  }
  depends_on = [aws_iam_role_policy_attachment.ssm, aws_route_table_association.public]
  tags       = { Name = var.project_name }
}
resource "aws_eip_association" "web" {
  instance_id   = aws_instance.web.id
  allocation_id = aws_eip.web.id
}
