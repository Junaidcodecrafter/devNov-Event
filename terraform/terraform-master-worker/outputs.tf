# DevNov — Terraform outputs (master-worker cluster)
# After `terraform apply`, these are printed so you can copy them
# for the next steps (Ansible + SSH + kubeadm join). No need to hunt
# in the console.

output "master_ip" {
  description = "Public IP of the master EC2 (control plane + Jenkins + monitoring)."
  value       = aws_instance.master.public_ip
}

output "worker_ip" {
  description = "Public IP of the worker EC2 (the DevNov app pods run here)."
  value       = aws_instance.worker.public_ip
}

output "master_private_ip" {
  description = "Private IP of the master EC2 (used inside the cluster)."
  value       = aws_instance.master.private_ip
}

output "worker_private_ip" {
  description = "Private IP of the worker EC2 (used inside the cluster)."
  value       = aws_instance.worker.private_ip
}

output "ssh_command_master" {
  description = "Command to log into the master EC2."
  value       = "ssh -i devnov-mw-key.pem ubuntu@${aws_instance.master.public_ip}"
}

output "ssh_command_worker" {
  description = "Command to log into the worker EC2."
  value       = "ssh -i devnov-mw-key.pem ubuntu@${aws_instance.worker.public_ip}"
}

output "jenkins_url" {
  description = "Jenkins will be here after the Ansible step (on the master)."
  value       = "http://${aws_instance.master.public_ip}:8080"
}

output "app_url" {
  description = "DevNov frontend will be here after the Kubernetes deploy step. With kubeadm a NodePort IS published on the node public IP, so no kubectl port-forward is needed — open this straight in the browser."
  value       = "http://${aws_instance.worker.public_ip}:30080"
}

output "grafana_url" {
  description = "Grafana will be here after the monitoring step (on the master)."
  value       = "http://${aws_instance.master.public_ip}:3000"
}

output "prometheus_url" {
  description = "Prometheus will be here after the monitoring step (on the master)."
  value       = "http://${aws_instance.master.public_ip}:9090"
}
