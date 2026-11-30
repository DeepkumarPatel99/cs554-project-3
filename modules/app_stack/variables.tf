variable "environment" {
  description = "Environment label used in resource names."
  type        = string

  validation {
    condition     = contains(["dev", "test"], var.environment)
    error_message = "Environment must be dev or test."
  }
}

variable "host_port" {
  description = "Local host port for the HTTP API."
  type        = number

  validation {
    condition = (
      var.host_port >= 1024 &&
      var.host_port <= 65535 &&
      floor(var.host_port) == var.host_port
    )
    error_message = "Host port must be an integer between 1024 and 65535."
  }
}