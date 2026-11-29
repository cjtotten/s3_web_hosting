output "website_url" {
  description = "nginx address (HTTPS with a self-signed certificate). Changes if the instance is stopped or replaced."
  value       = "https://${aws_instance.nginx.public_ip}"
}

output "instance_id" {
  description = "Use this to connect with Session Manager"
  value       = aws_instance.nginx.id
}
