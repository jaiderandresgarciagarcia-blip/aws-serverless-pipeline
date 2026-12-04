resource "aws_s3_bucket_notification" "raw" {
  bucket      = local.raw_bucket
  eventbridge = true
}

module "events_role" {
  source           = "git::https://github.com/jaiderandresgarciagarcia-blip/aws-terraform-data-platform.git//modules/iam_role?ref=v1.0.0"
  name             = "${local.prefix}-start-execution"
  trusted_services = ["events.amazonaws.com", "scheduler.amazonaws.com"]

  policy_statements = [{
    sid       = "StartPipeline"
    actions   = ["states:StartExecution"]
    resources = [module.state_machine.arn]
  }]
}

resource "aws_cloudwatch_event_rule" "file_arrived" {
  name = "${local.prefix}-file-arrived"
  event_pattern = jsonencode({
    source      = ["aws.s3"]
    detail-type = ["Object Created"]
    detail = {
      bucket = { name = [local.raw_bucket] }
      object = { key = [{ prefix = "incoming/" }] }
    }
  })
}

resource "aws_cloudwatch_event_target" "file_arrived" {
  rule     = aws_cloudwatch_event_rule.file_arrived.name
  arn      = module.state_machine.arn
  role_arn = module.events_role.arn

  input_transformer {
    input_paths    = { key = "$.detail.object.key" }
    input_template = "{\"keys\": [<key>]}"
  }
}

resource "aws_scheduler_schedule" "daily" {
  name                = "${local.prefix}-daily"
  schedule_expression = var.schedule
  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = module.state_machine.arn
    role_arn = module.events_role.arn
    input    = "{}"
  }
}
