# 서울 개발 서버의 ARM64 이미지와 호스트 보안 설정을 고정한다.
variable "ami_id" { type = string }
variable "instance_type" { type = string }

data "aws_ami" "al2023" {
  owners = ["amazon"]
  filter {
    name   = "image-id"
    values = [var.ami_id]
  }
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-*-arm64"]
  }
  filter {
    name   = "architecture"
    values = ["arm64"]
  }
}

resource "aws_instance" "api" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.web.id
  associate_public_ip_address = false
  vpc_security_group_ids      = [aws_security_group.web.id]
  iam_instance_profile        = "roomaround-dev-api"
  user_data                   = file("${path.module}/bootstrap.sh")
  user_data_replace_on_change = true
  tags                        = { Name = "roomaround-dev-api" }

  # EIP 연결 후 공급자가 공인 주소 유무를 true로 읽는다. 최초 할당은 위에서 끈다.
  lifecycle {
    ignore_changes = [associate_public_ip_address]
  }

  credit_specification {
    cpu_credits = "standard"
  }

  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 20
  }
  volume_tags = {
    Name        = "roomaround-dev-root"
    Project     = "roomaround"
    Environment = "dev"
    ManagedBy   = "terraform"
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "disabled"
  }

  depends_on = [aws_vpc_security_group_egress_rule.outbound]
}
