terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  prefix      = "pipeline-${var.environment}"
  lakehouse   = "lakehouse-${var.environment}"
  account     = data.aws_caller_identity.current.account_id
  raw_bucket  = "${local.lakehouse}-raw-${local.account}"
  lake_bucket = "${local.lakehouse}-lake-${local.account}"
  database    = replace("${local.lakehouse}_lakehouse", "-", "_")
  workgroup   = local.lakehouse
}

module "list_pending" {
  source        = "git::https://github.com/jaiderandresgarciagarcia-blip/aws-terraform-data-platform.git//modules/lambda_function?ref=v1.0.0"
  function_name = "${local.prefix}-list-pending"
  source_dir    = "${path.module}/../../lambdas/list_pending"
  handler       = "list_pending.handler"

  environment_variables = {
    RAW_BUCKET = local.raw_bucket
  }

  policy_statements = [{
    sid       = "ListIncoming"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${local.raw_bucket}"]
  }]
}

resource "aws_s3_object" "glue_script" {
  bucket = local.lake_bucket
  key    = "scripts/clean_trips.py"
  source = "${path.module}/../../glue/clean_trips.py"
  etag   = filemd5("${path.module}/../../glue/clean_trips.py")
}

module "glue_role" {
  source           = "git::https://github.com/jaiderandresgarciagarcia-blip/aws-terraform-data-platform.git//modules/iam_role?ref=v1.0.0"
  name             = "${local.prefix}-glue"
  trusted_services = ["glue.amazonaws.com"]

  policy_statements = [
    {
      sid       = "ReadRaw"
      actions   = ["s3:GetObject"]
      resources = ["arn:aws:s3:::${local.raw_bucket}/incoming/*"]
    },
    {
      sid       = "ReadScript"
      actions   = ["s3:GetObject"]
      resources = ["arn:aws:s3:::${local.lake_bucket}/scripts/*"]
    },
    {
      sid       = "WriteCurated"
      actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
      resources = ["arn:aws:s3:::${local.lake_bucket}/curated/*"]
    },
    {
      sid       = "ListLake"
      actions   = ["s3:ListBucket"]
      resources = ["arn:aws:s3:::${local.lake_bucket}"]
    },
    {
      sid       = "Logs"
      actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
      resources = ["arn:aws:logs:*:*:log-group:/aws-glue/*"]
    },
  ]
}

resource "aws_glue_job" "clean" {
  name         = "${local.prefix}-clean-trips"
  role_arn     = module.glue_role.arn
  max_capacity = 0.0625
  timeout      = 15

  command {
    name            = "pythonshell"
    python_version  = "3.9"
    script_location = "s3://${local.lake_bucket}/${aws_s3_object.glue_script.key}"
  }

  default_arguments = {
    "library-set"   = "analytics"
    "--raw_bucket"  = local.raw_bucket
    "--lake_bucket" = local.lake_bucket
  }
}

resource "aws_glue_catalog_table" "curated" {
  name          = "curated_trips"
  database_name = local.database
  table_type    = "EXTERNAL_TABLE"

  storage_descriptor {
    location      = "s3://${local.lake_bucket}/curated/current/"
    input_format  = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetOutputFormat"

    ser_de_info {
      serialization_library = "org.apache.hadoop.hive.ql.io.parquet.serde.ParquetHiveSerDe"
    }

    dynamic "columns" {
      for_each = {
        vendorid              = "int"
        tpep_pickup_datetime  = "timestamp"
        tpep_dropoff_datetime = "timestamp"
        passenger_count       = "bigint"
        trip_distance         = "double"
        pulocationid          = "int"
        dolocationid          = "int"
        payment_type          = "bigint"
        fare_amount           = "double"
        tip_amount            = "double"
        total_amount          = "double"
      }
      content {
        name = columns.key
        type = columns.value
      }
    }
  }
}

module "state_machine" {
  source      = "git::https://github.com/jaiderandresgarciagarcia-blip/aws-terraform-data-platform.git//modules/step_function?ref=v1.0.0"
  name        = "${local.prefix}-trips"
  lambda_arns = [module.list_pending.arn]

  definition = templatefile("${path.module}/templates/pipeline.asl.json", {
    list_pending_arn = module.list_pending.arn
    glue_job         = aws_glue_job.clean.name
    workgroup        = local.workgroup
    database         = local.database
    raw_bucket       = local.raw_bucket
  })

  extra_policy_statements = [
    {
      sid       = "RunGlue"
      actions   = ["glue:StartJobRun", "glue:GetJobRun", "glue:GetJobRuns", "glue:BatchStopJobRun"]
      resources = [aws_glue_job.clean.arn]
    },
    {
      sid       = "RunAthena"
      actions   = ["athena:StartQueryExecution", "athena:GetQueryExecution", "athena:StopQueryExecution"]
      resources = ["arn:aws:athena:${data.aws_region.current.region}:${local.account}:workgroup/${local.workgroup}"]
    },
    {
      sid     = "AthenaCatalog"
      actions = ["glue:GetDatabase", "glue:GetTable", "glue:UpdateTable"]
      resources = [
        "arn:aws:glue:${data.aws_region.current.region}:${local.account}:catalog",
        "arn:aws:glue:${data.aws_region.current.region}:${local.account}:database/${local.database}",
        "arn:aws:glue:${data.aws_region.current.region}:${local.account}:table/${local.database}/*",
      ]
    },
    {
      sid     = "AthenaData"
      actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket", "s3:GetBucketLocation"]
      resources = [
        "arn:aws:s3:::${local.lake_bucket}",
        "arn:aws:s3:::${local.lake_bucket}/*",
        "arn:aws:s3:::${local.lakehouse}-athena-${local.account}",
        "arn:aws:s3:::${local.lakehouse}-athena-${local.account}/*",
      ]
    },
    {
      sid     = "MoveRawFiles"
      actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
      resources = [
        "arn:aws:s3:::${local.raw_bucket}/incoming/*",
        "arn:aws:s3:::${local.raw_bucket}/processed/*",
        "arn:aws:s3:::${local.raw_bucket}/rejected/*",
      ]
    },
  ]
}
