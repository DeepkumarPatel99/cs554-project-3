output "endpoint" {
  description = "Local HTTP endpoint for the API."
  value       = module.app_stack.endpoint
}