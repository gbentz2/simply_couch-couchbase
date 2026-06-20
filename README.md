# simply_couch-couchbase

A [simply_couch](https://github.com/bterkuile/simply_couch) storage backend for
**Couchbase**. It implements the `SimplyCouch::Adapter` contract on the official
`couchbase` Ruby SDK, so an existing simply_couch app can swap CouchDB for
Couchbase **without changing model code** — same models, associations,
validations, finders.

> **CouchDB and Couchbase are not the same database.** They share a name and some
> lineage, but Couchbase has no CouchDB REST API and no JavaScript design-doc
> views. This gem talks to Couchbase the way Couchbase is meant to be used: the
> SDK for key/value access and **N1QL/SQL++** for queries. It is *not* a
> drop-in couchrest clone.

## Install

```ruby
# Gemfile
gem 'simply_couch'
gem 'simply_couch-couchbase'
gem 'couchbase' # the official SDK (pulled in as a dependency)
```

## Use

```ruby
require 'simply_couch/couchbase'

SimplyCouch.adapter = :couchbase
SimplyCouch.database_url =
  "couchbase://Administrator:password@localhost/my_bucket?scope=_default&collection=_default"

class User
  include SimplyCouch::Model
  property :name
  validates :name, presence: true
end

User.create(name: "Ada")   # KV upsert
User.find(id)              # KV get
User.all                   # N1QL SELECT
User.find_by_name("Ada")   # N1QL SELECT ... WHERE name = $key
User.count                 # N1QL SELECT COUNT(*)
```

## How it maps

| simply_couch / CouchDB | Couchbase implementation |
|---|---|
| document, `_id` | KV document, the `_id` is the document key |
| `_rev` (MVCC) | **CAS** token, stringified — used for optimistic locking on update |
| `_bulk_docs` | batched KV operations |
| `ModelViewSpec` / `DeletedModelViewSpec` (all / find_by / count) | **N1QL** via `N1qlTranslator`, with a primary index |
| custom / raw / properties views (associations) | **not auto-translatable** → `SimplyCouch::UnsupportedView`; supply explicit N1QL |
| CouchDB-native inline attachments (`has_couch_attached`) | unsupported — use `has_s3_attached` / `has_local_attached` |

### Caveats (read before relying on it)

- **Views:** only the structured finder/count specs translate automatically.
  Association views are hand-written CouchDB JavaScript and raise
  `SimplyCouch::UnsupportedView`. Full association parity needs per-relation N1QL
  and is out of scope for the first release.
- **`_rev` vs CAS:** a model's `_rev` is the CAS of its last write. Optimistic
  locking works (a stale update raises `SimplyCouch::Conflict`), but `_rev`
  values are not CouchDB-style revision strings and do not carry history.
- **Collation:** N1QL range/order semantics are not byte-for-byte identical to
  CouchDB view collation for mixed-type keys. The cases this gem emits are
  tested; exotic mixed-type keys may differ.
- **Indexes:** queries need a primary (or covering) GSI. `create_database!`
  creates a primary index for development/tests; design real indexes for prod.

## Testing

Pure translator unit tests need no server:

```bash
bundle exec rspec spec/n1ql_translator_spec.rb
```

The full adapter contract runs against a live Couchbase:

```bash
docker run -d --name cb -p 8091-8096:8091-8096 -p 11210:11210 couchbase:community
bash bin/ci_provision_couchbase.sh
COUCHBASE_URL="couchbase://Administrator:password@localhost/simply_couch_test" \
  bundle exec rspec spec/couchbase_adapter_spec.rb
```

The contract suite is the **same** `'a simply_couch adapter'` shared examples
that the couchrest backend passes — that is the proof the backend is swappable.

## License

MIT.
