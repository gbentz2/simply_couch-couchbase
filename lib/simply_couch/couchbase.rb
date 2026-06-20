# frozen_string_literal: true

require 'simply_couch'
require 'simply_couch/couchbase/version'

# Register the Couchbase backend with simply_couch. The adapter (and the
# couchbase SDK) load lazily, only when SimplyCouch.adapter = :couchbase is
# actually used.
#
# Usage:
#   require 'simply_couch/couchbase'
#   SimplyCouch.adapter = :couchbase
#   SimplyCouch.database_url =
#     "couchbase://user:pass@localhost/my_bucket?scope=_default&collection=_default"
SimplyCouch.register_adapter(
  :couchbase,
  'SimplyCouch::Adapters::Couchbase',
  require_path: 'simply_couch/adapters/couchbase'
)
