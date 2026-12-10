# DevNov — Terraform: create one fresh EC2 for Jenkins + Minikube
# In simple words: this file tells AWS "make me a machine, open the
# ports we need, and give me a key to log into it". Nothing is clicked
# by hand in the AWS console.

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# Always use the newest Ubuntu 22.04 image in this region,
# instead of hard-coding an AMI id that can go out of date.
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical (Ubuntu)

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# --- SSH key: Terraform makes a brand-new key pair for this machine ---
# The private key is saved as devnov-key.pem next to these files.
# Keep that file safe and never commit it to GitHub.
resource "tls_private_key" "devnov" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "devnov" {
  key_name   = "devnov-key"
  public_key = tls_private_key.devnov.public_key_openssh
}

resource "local_file" "devnov_key" {
  content         = tls_private_key.devnov.private_key_pem
  filename        = "${path.module}/devnov-key.pem"
  file_permission = "0400"
}

# --- Security group: which ports are open to the internet ---
# 22     SSH
# 80/443 Web
# 8080   Jenkins
# 30080  DevNov frontend (Kubernetes NodePort)
# 3000   Grafana
# 9090   Prometheus
# 9000   SonarQube (bonus)
resource "aws_security_group" "devnov" {
  name        = "devnov-sg"
  description = "DevNov: SSH, Jenkins, app, Grafana, Prometheus, SonarQube"

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "Jenkins"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "DevNov frontend NodePort"
    from_port   = 30080
    to_port     = 30080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "Grafana"
    from_port   = 3000
    to_port     = 3000
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "Prometheus"
    from_port   = 9090
    to_port     = 9090
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "SonarQube"
    from_port   = 9000
    to_port     = 9000
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Allow all outgoing traffic (apt, Docker Hub, GitHub)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "devnov-sg"
    Project = "devnov"
  }
}

# --- The EC2 machine itself ---
# t3.medium = 2 CPUs + 4 GB RAM. That is the minimum Minikube needs.
# A t2.micro (1 CPU, 1 GB) will not run Jenkins + Minikube properly.
# 30 GB disk: Docker images + Minikube need more than the 8 GB default.
resource "aws_instance" "devnov" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.devnov.key_name
  vpc_security_group_ids = [aws_security_group.devnov.id]

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
  }

  tags = {
    Name    = "devnov-ec2"
    Project = "devnov"
  }
}
