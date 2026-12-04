variable "environment" {
  type = string
}

variable "schedule" {
  type    = string
  default = "cron(0 6 * * ? *)"
}

variable "alert_emails" {
  type    = list(string)
  default = []
}
