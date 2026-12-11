# One table, created in the primary region, with optional replicas (global table).
# Item types share the partition key:
#   FLAG#<key>       flag definition
#   IDEM#<request>   idempotency record for admin writes, expired by TTL
resource "aws_dynamodb_table" "this" {
  name             = var.table_name
  billing_mode     = "PAY_PER_REQUEST"
  hash_key         = "pk"
  stream_enabled   = true # required for global table replication
  stream_view_type = "NEW_AND_OLD_IMAGES"

  attribute {
    name = "pk"
    type = "S"
  }

  ttl {
    attribute_name = "expiresAt"
    enabled        = true
  }

  dynamic "replica" {
    for_each = toset(var.replica_regions)
    content {
      region_name = replica.value
    }
  }
}
