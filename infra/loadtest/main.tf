# Short-lived k6 load generator in the primary VPC, so load does not cross the internet.
# No SSH and no inbound ports: commands run through SSM Run Command.
# Create it for a test window, then destroy it.

data "terraform_remote_state" "primary" {
  backend = "local"
  config  = { path = "${path.module}/../envs/primary/terraform.tfstate" }
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "loadgen" {
  name               = "ff-loadgen"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.loadgen.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "loadgen" {
  name = "ff-loadgen"
  role = aws_iam_role.loadgen.name
}

resource "aws_security_group" "loadgen" {
  name        = "ff-loadgen"
  description = "k6 load generator: outbound only"
  vpc_id      = data.terraform_remote_state.primary.outputs.vpc_id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "loadgen" {
  ami                                  = data.aws_ssm_parameter.al2023.value
  instance_type                        = var.instance_type
  subnet_id                            = data.terraform_remote_state.primary.outputs.public_subnet_ids[0]
  vpc_security_group_ids               = [aws_security_group.loadgen.id]
  iam_instance_profile                 = aws_iam_instance_profile.loadgen.name
  associate_public_ip_address          = true
  instance_initiated_shutdown_behavior = "terminate"

  # k6 + jq, and file-descriptor limits high enough for thousands of connections.
  user_data = <<-EOT
    #!/bin/bash
    set -eux
    dnf install -y https://dl.k6.io/rpm/repo.rpm
    dnf install -y k6 jq
    echo '* soft nofile 250000' >> /etc/security/limits.conf
    echo '* hard nofile 250000' >> /etc/security/limits.conf
    sysctl -w net.ipv4.ip_local_port_range="1024 65535"
    sysctl -w net.ipv4.tcp_tw_reuse=1
    touch /var/tmp/loadgen-ready
  EOT

  root_block_device {
    volume_size = 10
    volume_type = "gp3"
  }

  tags = { Name = "ff-loadgen" }
}
