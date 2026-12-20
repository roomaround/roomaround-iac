variable "aws_account_id" {
  type        = string
  description = "작업을 허용할 대상 AWS 계정 번호."
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "AWS 계정 번호는 숫자 12자리여야 합니다."
  }
}

variable "aws_region" {
  type        = string
  description = "인프라를 관리할 AWS 리전."
  default     = "ap-northeast-2"
  nullable    = false
  validation {
    condition     = var.aws_region == "ap-northeast-2"
    error_message = "상태와 리소스는 서울 리전을 사용합니다."
  }
}

variable "environment" {
  type        = string
  description = "배포 대상 환경. 원격 상태도 환경별로 분리합니다."
  nullable    = false

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "환경은 dev 또는 prod여야 합니다."
  }
}
