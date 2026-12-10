# DevNov — Terraform outputs
# After `terraform apply`, these are printed so you can copy them
# for the next step (Ansible + SSH). No need to hunt in the console.

output "public_ip" {
  description = "Public IP of the new EC2 machine."
  value       = aws_instance.devnov.public_ip
}

output "public_dns" {
  description = "Public DNS name of the new EC2 machine."
  value       = aws_instance.devnov.public_dns
}

output "ssh_command" {
  description = "Command to log into the new EC2 machine."
  value       = "ssh -i devnov-key.pem ubuntu@${aws_instance.devnov.public_ip}"
}

output "jenkins_url" {
  description = "Jenkins will be here after the Ansible step."
  value       = "http://${aws_instance.devnov.public_ip}:8080"
}

output "app_url" {
  description = "DevNov frontend will be here after the Kubernetes deploy step."
  value       = "http://${aws_instance.devnov.public_ip}:30080"
}
