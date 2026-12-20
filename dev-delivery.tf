# 개발 전용 배포 권한은 저장소와 인스턴스 식별자를 확인한 뒤에만 활성화한다.
variable "dev_delivery" {
  description = "GitHub 소유자와 저장소 숫자 ID. 서버 교체 전에 instance_id만 생략하면 읽기와 배포를 중지한다."
  type = object({
    owner_id       = string
    repository_id  = string
    instance_id    = optional(string)
    runtime_access = optional(bool, false)
  })
  default = null
  validation {
    condition = var.dev_delivery == null ? true : (
      var.environment == "dev" && var.aws_region == "ap-northeast-2" &&
      can(regex("^[1-9][0-9]*$", var.dev_delivery.owner_id)) &&
      can(regex("^[1-9][0-9]*$", var.dev_delivery.repository_id)) &&
      (var.dev_delivery.instance_id == null || can(regex("^i-[0-9a-f]{17}$", var.dev_delivery.instance_id)))
    )
    error_message = "서울 dev 전용 인스턴스와 GitHub 숫자 ID를 지정하세요."
  }
}

module "dev_delivery" {
  source   = "./modules/dev-delivery"
  for_each = var.dev_delivery == null ? {} : { dev = var.dev_delivery }

  owner_id           = each.value.owner_id
  repository_id      = each.value.repository_id
  instance_id        = each.value.instance_id
  runtime_account_id = each.value.runtime_access && each.value.instance_id != null ? var.aws_account_id : null
}
