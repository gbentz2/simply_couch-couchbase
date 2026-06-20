Changelog
=============

0.1.0
-----
- Initial release: Couchbase storage backend for simply_couch.
  - `SimplyCouch::Adapters::Couchbase` implements the simply_couch adapter
    contract on the official `couchbase` SDK (key/value + N1QL/SQL++).
  - Documents are stored as KV JSON keyed by `_id`; CouchDB's `_rev` is mapped
    onto Couchbase's CAS for optimistic locking.
  - `N1qlTranslator` renders the structured `ModelViewSpec` /
    `DeletedModelViewSpec` (all_documents / find_by_* / count) to N1QL. Custom,
    raw and properties views raise `SimplyCouch::UnsupportedView` — supply an
    explicit query for those.
  - Passes the shared `'a simply_couch adapter'` contract examples.
