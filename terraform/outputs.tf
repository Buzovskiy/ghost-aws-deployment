output "instance_id" { value = aws_instance.web.id }
output "region" { value = var.region }
output "public_url" { value = local.url }
output "public_ip" { value = aws_eip.web.public_ip }
output "security_group_id" { value = aws_security_group.web.id }
