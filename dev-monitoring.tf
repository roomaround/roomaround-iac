# 운영자가 승인한 서울 dev 전용 알림 주제 ARN으로 관측 리소스를 활성화한다.
variable "dev_alarm_topic_arn" {
  description = "서울 dev 전용 SNS 주제를 관측 리소스와 함께 새로 관리할 때 지정한다."
  type        = string
  default     = null
  validation {
    condition = var.dev_alarm_topic_arn == null ? true : (
      var.environment == "dev" && var.dev_server != null &&
      var.dev_alarm_topic_arn == "arn:aws:sns:ap-northeast-2:${var.aws_account_id}:roomaround-dev-ops"
    )
    error_message = "개발 서버와 동일 계정의 서울 전용 SNS 주제를 확인하세요."
  }
}
