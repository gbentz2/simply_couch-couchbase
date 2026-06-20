# frozen_string_literal: true

require_relative 'lib/simply_couch/couchbase/version'

Gem::Specification.new do |s|
  s.name        = 'simply_couch-couchbase'
  s.version     = SimplyCouch::Couchbase::VERSION
  s.license     = 'MIT'

  s.summary     = 'Couchbase storage backend for simply_couch'
  s.description = 'A simply_couch storage adapter that runs models on Couchbase ' \
                  'via the official couchbase SDK (key/value + N1QL/SQL++), so a ' \
                  'simply_couch app can swap CouchDB for Couchbase without changing ' \
                  'model code.'
  s.authors     = ['Benjamin ter Kuile']
  s.email       = 'bterkuile@gmail.com'
  s.homepage    = 'https://github.com/bterkuile/simply_couch-couchbase'

  s.required_ruby_version = '>= 3.1'

  s.metadata = {
    'source_code_uri'       => 'https://github.com/bterkuile/simply_couch-couchbase',
    'bug_tracker_uri'       => 'https://github.com/bterkuile/simply_couch-couchbase/issues',
    'rubygems_mfa_required' => 'true'
  }

  s.files = Dir[
    'lib/**/*.rb',
    'LICENSE.txt',
    'README.md',
    'CHANGELOG.md'
  ]
  s.require_paths = ['lib']

  s.add_dependency 'simply_couch', '>= 0.2'
  s.add_dependency 'couchbase',    '>= 3.0'

  s.add_development_dependency 'rspec', '~> 3.0'
end
