variable "environment" {
  description = "Environment name, used in resource names (for example dev or staging)."
  type        = string
  default     = "dev"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,15}$", var.environment))
    error_message = "environment must be 2-16 characters: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "nginx_port" {
  description = "Host port that Nginx is published on."
  type        = number
  default     = 8081

  validation {
    condition     = var.nginx_port >= 1024 && var.nginx_port <= 65535
    error_message = "nginx_port must be between 1024 and 65535."
  }
}

variable "app_image" {
  description = "Local image of the Flask app. Build it first: docker build -t opsforge-app:dev ./app"
  type        = string
  default     = "opsforge-app:dev"
}

variable "nginx_image" {
  description = "Nginx image (pinned version)."
  type        = string
  default     = "nginx:1.27-alpine"
}

variable "app_version" {
  description = "Version string reported by the app."
  type        = string
  default     = "1.0.0"
}

variable "docker_host" {
  description = "Docker daemon address."
  type        = string
  default     = "unix:///var/run/docker.sock"
}
