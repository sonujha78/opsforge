provider "docker" {
  host = var.docker_host
}

locals {
  name_prefix = "opsforge-${var.environment}"

  labels = {
    project     = "opsforge"
    environment = var.environment
    managed-by  = "terraform"
  }
}

# The app image must already exist locally (built in the app/ step).
data "docker_image" "app" {
  name = var.app_image
}

# keep_locally: never delete an image that other stacks may be using.
resource "docker_image" "nginx" {
  name         = var.nginx_image
  keep_locally = true
}

resource "docker_network" "main" {
  name   = "${local.name_prefix}-net"
  driver = "bridge"

  dynamic "labels" {
    for_each = local.labels
    content {
      label = labels.key
      value = labels.value
    }
  }
}

resource "docker_container" "app" {
  name          = "${local.name_prefix}-app"
  image         = data.docker_image.app.id
  restart       = "unless-stopped"
  env           = ["APP_VERSION=${var.app_version}", "APP_ENV=${var.environment}"]
  security_opts = ["no-new-privileges"]

  capabilities {
    drop = ["ALL"]
  }

  networks_advanced {
    name    = docker_network.main.name
    aliases = ["app"]
  }

  healthcheck {
    test         = ["CMD", "python", "-c", "import urllib.request; urllib.request.urlopen('http://localhost:5000/health', timeout=2)"]
    interval     = "10s"
    timeout      = "3s"
    retries      = 3
    start_period = "5s"
  }

  dynamic "labels" {
    for_each = local.labels
    content {
      label = labels.key
      value = labels.value
    }
  }

  wait         = true
  wait_timeout = 60
}

resource "docker_container" "nginx" {
  name          = "${local.name_prefix}-nginx"
  image         = docker_image.nginx.image_id
  restart       = "unless-stopped"
  security_opts = ["no-new-privileges"]

  ports {
    internal = 80
    external = var.nginx_port
  }

  volumes {
    host_path      = abspath("${path.module}/../nginx/default.conf")
    container_path = "/etc/nginx/conf.d/default.conf"
    read_only      = true
  }

  networks_advanced {
    name = docker_network.main.name
  }

  healthcheck {
    test         = ["CMD", "wget", "-qO-", "http://127.0.0.1/health"]
    interval     = "10s"
    timeout      = "3s"
    retries      = 3
    start_period = "5s"
  }

  dynamic "labels" {
    for_each = local.labels
    content {
      label = labels.key
      value = labels.value
    }
  }

  wait         = true
  wait_timeout = 60

  depends_on = [docker_container.app]
}
