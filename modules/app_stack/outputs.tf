output "endpoint" {
  description = "Local HTTP endpoint for the API."
  value       = "http://127.0.0.1:${var.host_port}"
}