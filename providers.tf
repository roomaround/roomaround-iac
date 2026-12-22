provider "aws" {
  profile             = var.environment == "dev" && var.dev_server != null ? "roomaround-dev-server" : null
  region              = var.aws_region
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = {
      Project     = "roomaround"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {
  lifecycle {
    postcondition {
      condition = var.environment == "dev" && var.dev_server != null ? anytrue([
        for role in concat(
          ["roomaround-dev-server-plan", "roomaround-dev-server-apply"],
          var.dev_alarm_topic_arn == null ? [] : ["roomaround-dev-monitoring-plan", "roomaround-dev-monitoring-apply"],
          try(var.dev_delivery.instance_id, null) == null ? [] : ["roomaround-dev-delivery-plan", "roomaround-dev-delivery-apply"]
        ) :
        startswith(self.arn, "arn:aws:sts::${var.aws_account_id}:assumed-role/${role}/")
      ]) : startswith(self.arn, "arn:aws:sts::${var.aws_account_id}:assumed-role/roomaround-${var.environment}-terraform/")
      error_message = "계정과 환경에 맞는 전용 임시 역할을 사용하세요."
    }
  }
}
