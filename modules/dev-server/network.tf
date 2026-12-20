# 개발 호스트의 웹 진입점과 인터넷 경로를 관리한다.
resource "aws_vpc" "dev" {
  cidr_block           = "10.64.0.0/24"
  enable_dns_hostnames = true
  tags                 = { Name = "roomaround-dev" }
}

resource "aws_subnet" "web" {
  vpc_id                  = aws_vpc.dev.id
  cidr_block              = "10.64.0.0/26"
  map_public_ip_on_launch = false
  tags                    = { Name = "roomaround-dev-web" }
}

resource "aws_internet_gateway" "dev" {
  vpc_id = aws_vpc.dev.id
}

resource "aws_route_table" "web" {
  vpc_id = aws_vpc.dev.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.dev.id
  }
}

resource "aws_route_table_association" "web" {
  route_table_id = aws_route_table.web.id
  subnet_id      = aws_subnet.web.id
}

resource "aws_security_group" "web" {
  name   = "roomaround-dev-web"
  vpc_id = aws_vpc.dev.id
}

resource "aws_vpc_security_group_ingress_rule" "web" {
  for_each          = toset(["80", "443"])
  security_group_id = aws_security_group.web.id
  ip_protocol       = "tcp"
  from_port         = tonumber(each.key)
  to_port           = tonumber(each.key)
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "outbound" {
  for_each          = toset(["443", "5432"])
  security_group_id = aws_security_group.web.id
  ip_protocol       = "tcp"
  from_port         = tonumber(each.key)
  to_port           = tonumber(each.key)
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_eip" "web" {
  domain = "vpc"
  tags   = { Name = "roomaround-dev-web" }
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_eip_association" "web" {
  allocation_id = aws_eip.web.id
  instance_id   = aws_instance.api.id
  depends_on    = [aws_route_table_association.web]
}
