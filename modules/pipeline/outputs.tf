output "state_machine_arn" {
  value = module.state_machine.arn
}

output "raw_bucket" {
  value = local.raw_bucket
}

output "alerts_topic" {
  value = aws_sns_topic.alerts.arn
}
