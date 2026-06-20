# frozen_string_literal: true

require 'simply_couch/couchbase'

Dir.glob('spec/support/**/*.rb').each { |f| require f.sub(%r{^spec/}, '') }

# Live Couchbase connection for the contract suite. Set COUCHBASE_URL to run it;
# when unset, the contract spec is skipped (translator unit tests still run).
COUCHBASE_URL = ENV['COUCHBASE_URL'] # e.g. couchbase://Administrator:password@localhost/simply_couch_test
COUCHBASE_AVAILABLE = !COUCHBASE_URL.to_s.empty?

RSpec.configure do |config|
  config.expect_with(:rspec) { |c| c.syntax = [:expect, :should] }
  config.color = true

  config.before(:each, :couchbase) do
    skip 'set COUCHBASE_URL to run the live Couchbase contract suite' unless COUCHBASE_AVAILABLE
    SimplyCouch.adapter = :couchbase
    SimplyCouch.database_url = COUCHBASE_URL
    db = SimplyCouch.database_for(COUCHBASE_URL)
    db.create_database! # ensure primary index
    db.drop_database!   # clear documents between examples
  end
end
