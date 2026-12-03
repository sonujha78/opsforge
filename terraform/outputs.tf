output "app_url" {
  description = "URL of the stack through Nginx."
  value       = "http://localhost:${var.nginx_port}"
}

output "network_name" {
  description = "Docker network created for this environment."
  value       = docker_network.main.name
}

output "container_names" {
  description = "Containers created by Terraform."
  value = {
    app   = docker_container.app.name
    nginx = docker_container.nginx.name
  }
}
