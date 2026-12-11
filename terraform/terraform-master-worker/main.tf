# DevNov — Terraform: create TWO fresh EC2s for a kubeadm master-worker cluster
# In simple words: this file tells AWS "make me two machines, open the
# ports we need, and give me one key to log into both". Nothing is
# clicked by hand in the AWS console.
#
# THE PLAN — two machines, two jobs:
#   MASTER: Kubernetes control plane (kubeadm) + Jenkins + monitoring
#           (Prometheus/Grafana in Docker).
#   WORKER: kubelet + containerd only. The DevNov app pods run here.
#
# This REPLACES the old single Minikube EC2 (i-0aa4c47ab3fe0d0d5,
# 13.61.35.35). Destroy that old EC2 ONLY AFTER the new cluster is
# proven working. A fresh pair is recommended over reusing the Minikube
# machine: it still has Minikube / Docker-driver state on it, and a
# clean pair avoids that old state breaking the kubeadm setup.
#
# COST WARNING: both machines are m7i-flex.large, which is PAID —
# about $0.08/hour EACH, about $120/month for both if left running
# 24/7. Destroy everything (`terraform destroy`) after submission.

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

# --- SSH key: Terraform makes ONE brand-new key pair, shared by both machines ---
# The private key is saved as devnov-mw-key.pem next to these files.
# Keep that file safe and never commit it to GitHub.
resource "tls_private_key" "devnov" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "devnov" {
  key_name   = "devnov-mw-key"
  public_key = tls_private_key.devnov.public_key_openssh
}

resource "local_file" "devnov_key" {
  content         = tls_private_key.devnov.private_key_pem
  filename        = "${path.module}/devnov-mw-key.pem"
  file_permission = "0400"
}

# --- Security groups: which ports are open ---
# Plain words: kubeadm nodes talk to each other on MANY ports (API,
# kubelet, etcd, networking, and more). Instead of listing every single
# one, the two security groups TRUST EACH OTHER: each group allows all
# traffic from itself and from the other group (see the
# aws_security_group_rule resources below). The ports opened to the
# whole internet (0.0.0.0/0) are only the ones a human needs to reach:
#   22     SSH
#   6443   Kubernetes API (master only) — kubectl / kubeadm join
#   8080   Jenkins (master only)
#   3000   Grafana (master only)
#   9090   Prometheus (master only)
#   10250  kubelet
#   30000-32767  Kubernetes NodePort range (the DevNov app: 30080)
# 6443 / 8080 / 3000 / 9090 are open to the internet ONLY because this
# is a class demo. On a real setup they would be locked to your own IP.

# --- MASTER security group ---
resource "aws_security_group" "master" {
  name        = "devnov-master-sg"
  description = "DevNov master: SSH, K8s API, Jenkins, Grafana, Prometheus, kubelet, NodePorts"

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "Kubernetes API"
    from_port   = 6443
    to_port     = 6443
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
    description = "kubelet"
    from_port   = 10250
    to_port     = 10250
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "Kubernetes NodePort range"
    from_port   = 30000
    to_port     = 32767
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
    Name    = "devnov-master-sg"
    Project = "devnov"
  }
}

# Master trusts itself: all traffic from any machine in the master
# security group (master <-> worker node traffic uses many ports).
resource "aws_security_group_rule" "master_self" {
  type                     = "ingress"
  from_port                = 0
  to_port                  = 0
  protocol                 = "-1"
  security_group_id        = aws_security_group.master.id
  source_security_group_id = aws_security_group.master.id
  description              = "All traffic from the master security group itself"
}

# --- WORKER security group ---
resource "aws_security_group" "worker" {
  name        = "devnov-worker-sg"
  description = "DevNov worker: SSH, kubelet, NodePorts (app runs here)"

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "kubelet"
    from_port   = 10250
    to_port     = 10250
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "Kubernetes NodePort range"
    from_port   = 30000
    to_port     = 32767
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
    Name    = "devnov-worker-sg"
    Project = "devnov"
  }
}

# Worker trusts itself: all traffic from any machine in the worker
# security group.
resource "aws_security_group_rule" "worker_self" {
  type                     = "ingress"
  from_port                = 0
  to_port                  = 0
  protocol                 = "-1"
  security_group_id        = aws_security_group.worker.id
  source_security_group_id = aws_security_group.worker.id
  description              = "All traffic from the worker security group itself"
}

# Worker trusts the master: all traffic from the master security group
# (kubeadm join, API server, kubelet and cluster networking).
resource "aws_security_group_rule" "worker_from_master" {
  type                     = "ingress"
  from_port                = 0
  to_port                  = 0
  protocol                 = "-1"
  security_group_id        = aws_security_group.worker.id
  source_security_group_id = aws_security_group.master.id
  description              = "All traffic from the master security group"
}

# --- The two EC2 machines ---
# Both are m7i-flex.large = 2 CPUs + 8 GB RAM. Both nodes use it:
# the master runs the control plane + Jenkins + monitoring, and the
# worker runs the app pods — neither fits on a tiny machine.
# 30 GB disk: Docker images + Kubernetes need more than the 8 GB default.
resource "aws_instance" "master" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.devnov.key_name
  vpc_security_group_ids = [aws_security_group.master.id]

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
  }

  tags = {
    Name    = "devnov-master"
    Project = "devnov"
  }
}

resource "aws_instance" "worker" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.devnov.key_name
  vpc_security_group_ids = [aws_security_group.worker.id]

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
  }

  tags = {
    Name    = "devnov-worker"
    Project = "devnov"
  }
}
