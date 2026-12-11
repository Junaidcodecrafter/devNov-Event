# DevNov — Terraform variables
# Change these in terraform.tfvars (see terraform.tfvars.example)
# instead of editing main.tf.

variable "aws_region" {
  description = "AWS region for the EC2 machine. eu-north-1 is Stockholm, the same region as Junaid's old EC2."
  type        = string
  default     = "eu-north-1"
}

variable "instance_type" {
  description = "EC2 size for BOTH nodes (master and worker). m7i-flex.large (2 CPU, 8 GB RAM) — the live instance was resized to this in the AWS console on 2026-12-11 after the t3.micro (1 GB RAM) kept overloading (load 24.57, apiserver stopped). Do NOT revert to t3.micro: a future terraform apply would shrink the machines again and bring the crashes back. This size is PAID, not Free Tier eligible: about $0.08/hour EACH, about $120/month for both if left running 24/7 — destroy after submission. (The account rejected t3.medium on 2026-12-11 as not Free Tier eligible.)"
  type        = string
  default     = "m7i-flex.large"
}

variable "dockerhub_username" {
  description = "Docker Hub username, used later by Jenkins to name the images."
  type        = string
  default     = "junaidmehmood1"
}
