# nginx on EC2: asks for a login, then proxies to the private S3 bucket.

# --- Network: a separate VPC, so existing resources aren't affected ---

data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

resource "aws_vpc" "web" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = local.full_bucket_name }
}

resource "aws_internet_gateway" "web" {
  vpc_id = aws_vpc.web.id

  tags = { Name = local.full_bucket_name }
}

resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.web.id
  cidr_block        = "10.20.1.0/24"
  availability_zone = data.aws_availability_zones.available.names[0]

  tags = { Name = local.full_bucket_name }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.web.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.web.id
  }

  tags = { Name = local.full_bucket_name }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# Sends S3 traffic through an endpoint that the bucket policy can recognise
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.web.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.public.id]

  tags = { Name = local.full_bucket_name }
}

resource "aws_security_group" "nginx" {
  name_prefix = "nginx-site-"
  description = "HTTPS to nginx"
  vpc_id      = aws_vpc.web.id

  ingress {
    description = "HTTPS from allowed addresses"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.allowed_cidr]
  }

  egress {
    description = "All outbound (packages, S3, Session Manager)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# --- Shell access through Session Manager (no SSH port or key pair) ---

resource "aws_iam_role" "nginx" {
  name_prefix = "nginx-site-"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.nginx.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "nginx" {
  name_prefix = "nginx-site-"
  role        = aws_iam_role.nginx.name
}

# --- The server ---

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_instance" "nginx" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.nginx.id]
  iam_instance_profile        = aws_iam_instance_profile.nginx.name
  associate_public_ip_address = true

  # Strip Windows line endings, which would break the script on Linux
  user_data = replace(templatefile("${path.module}/nginx/user_data.sh.tftpl", {
    nginx_conf = templatefile("${path.module}/nginx/site.conf.tftpl", {
      s3_host = "${aws_s3_bucket.site.id}.s3.${var.region}.amazonaws.com"
    })
  }), "\r\n", "\n")

  # Changing the script or nginx config builds a new server (users must be re-added)
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  lifecycle {
    # Don't replace the server just because Amazon published a newer image
    ignore_changes = [ami]
  }

  depends_on = [
    aws_route_table_association.public,
    aws_vpc_endpoint.s3,
    aws_iam_role_policy_attachment.ssm,
  ]

  tags = { Name = "${local.full_bucket_name}-nginx" }
}
