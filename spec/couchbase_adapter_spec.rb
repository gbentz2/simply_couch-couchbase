# frozen_string_literal: true

require 'spec_helper'
require 'simply_couch/adapters/couchbase' # resolve the constant for `describe`

# Proves the Couchbase backend satisfies the same contract as the couchrest
# backend, using the shared examples shipped with simply_couch. Tagged :couchbase
# so it is skipped unless COUCHBASE_URL is set (see spec_helper).
RSpec.describe SimplyCouch::Adapters::Couchbase, :couchbase do
  it_behaves_like 'a simply_couch adapter'
end
