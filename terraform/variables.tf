# DevNov — Terraform variables
# Change these in terraform.tfvars (see terraform.tfvars.example)
# instead of editing main.tf.

variable "aws_region" {
  description = "AWS region for the EC2 machine. eu-north-1 is Stockholm, the same region as Junaid's old EC2."
  type        = string
  default     = "eu-north-1"
}

variable "instance_type" {
  description = "EC2 size. t3.medium (2 CPU, 4 GB RAM) is the minimum for Jenkins + Minikube together."
  type        = string
  default     = "t3.medium"
}

variable "dockerhub_username" {
  description = "Docker Hub username, used later by Jenkins to name the images."
  type        = string
  default     = "junaidmehmood1"
}
