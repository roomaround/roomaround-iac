# 명시적으로 승인된 개발 구성만 서울 리전에 만든다.
variable "dev_server" {
  description = "비활성 상태가 기본이다. 활성화 후 null로 바꾸면 삭제 계획이 생긴다."
  type = object({
    ami_id        = string
    instance_type = optional(string, "t4g.micro")
  })
  default = null
  validation {
    condition = var.dev_server == null ? true : (
      var.environment == "dev" && var.aws_region == "ap-northeast-2" &&
      can(regex("^ami-[0-9a-f]{17}$", var.dev_server.ami_id)) &&
      contains(["t4g.micro", "t4g.small"], var.dev_server.instance_type)
    )
    error_message = "서울 dev의 고정 ARM64 AMI ID와 t4g.micro 또는 t4g.small만 지원합니다."
  }
}

module "dev_server" {
  source   = "./modules/dev-server"
  for_each = var.dev_server == null ? {} : { dev = var.dev_server }

  alarm_topic_arn = var.dev_alarm_topic_arn
  ami_id          = each.value.ami_id
  instance_type   = each.value.instance_type
}
