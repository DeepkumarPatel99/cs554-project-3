resource "docker_network" "private" {
  name   = "project3-${var.environment}-network"
  driver = "bridge"
}

resource "docker_volume" "redis_data" {
  name = "project3-${var.environment}-redis-data"
}

resource "docker_image" "redis" {
  name         = "redis:7-alpine"
  keep_locally = true
}

resource "docker_image" "api" {
  name         = "cs454-project3-api:1.0"
  keep_locally = true
}

resource "docker_container" "redis" {
  name  = "project3-${var.environment}-redis"
  image = docker_image.redis.image_id

  command = ["redis-server", "--appendonly", "yes"]

  networks_advanced {
    name = docker_network.private.name
  }

  volumes {
    volume_name    = docker_volume.redis_data.name
    container_path = "/data"
  }
}

resource "docker_container" "api" {
  name  = "project3-${var.environment}-api"
  image = docker_image.api.image_id

  env = [
    "PORT=3000",
    "REDIS_HOST=${docker_container.redis.name}",
    "REDIS_PORT=6379",
    "SERVICE_NAME=project3-${var.environment}"
  ]

  networks_advanced {
    name = docker_network.private.name
  }

  ports {
    internal = 3000
    external = var.host_port
    ip       = "127.0.0.1"
  }
}