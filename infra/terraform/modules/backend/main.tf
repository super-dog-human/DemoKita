data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  name = "demosirube-${var.env}"
  ssm_parameter_arn = join(":", [
    "arn", data.aws_partition.current.partition, "ssm",
    data.aws_region.current.region, data.aws_caller_identity.current.account_id,
    "parameter/demosirube/${var.env}/*",
  ])
}
