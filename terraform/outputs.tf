output "jenkins_public_ip" {
  description = "Public IP of the Jenkins EC2 instance"
  value       = aws_instance.jenkins.public_ip
}

output "jenkins_url" {
  description = "Jenkins URL"
  value       = "http://${aws_instance.jenkins.public_ip}:8080"
}

output "sonarqube_url" {
  description = "SonarQube URL"
  value       = "http://${aws_instance.jenkins.public_ip}:9000"
}

output "artifactory_url" {
  description = "Artifactory UI URL"
  value       = "http://${aws_instance.jenkins.public_ip}:8082"
}

output "ssh_command" {
  description = "SSH command for the Jenkins server"
  value       = "ssh -i <path-to-key.pem> ec2-user@${aws_instance.jenkins.public_ip}"
}

output "eks_cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_name
}

output "eks_cluster_endpoint" {
  description = "EKS cluster API endpoint"
  value       = module.eks.cluster_endpoint
}

output "update_kubeconfig_command" {
  description = "Command to configure kubectl against the new cluster"
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}
