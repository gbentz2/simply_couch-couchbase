# frozen_string_literal: true

require 'securerandom'
require 'uri'
require 'couchbase'

module SimplyCouch
  module Adapters
    # Couchbase storage backend for simply_couch, on the official couchbase SDK.
    #
    # Documents are stored as key/value JSON (the document key is the model _id);
    # queries go through N1QL/SQL++ via N1qlTranslator. CouchDB's MVCC `_rev` is
    # mapped onto Couchbase's CAS token: a model's `_rev` is the stringified CAS
    # of its last successful write, and updates use it for optimistic locking.
    #
    # Connection string (passed as SimplyCouch.database_url):
    #   couchbase://user:pass@host/bucket?scope=SCOPE&collection=COLLECTION
    # scope/collection default to _default.
    class Couchbase < SimplyCouch::Adapter
      attr_reader :cluster, :bucket_name, :scope_name, :collection_name

      def initialize(connection = nil)
        cfg = parse_connection(connection)
        @bucket_name     = cfg[:bucket]
        @scope_name      = cfg[:scope]      || '_default'
        @collection_name = cfg[:collection] || '_default'
        @cluster = ::Couchbase::Cluster.connect(cfg[:conn_str], cfg[:user], cfg[:password])
      end

      # --- single document ----------------------------------------------------

      def save_document(document, validate = true)
        if document.new?
          create_document(document, validate)
        else
          update_document(document, validate)
        end
      rescue ::Couchbase::Error::CasMismatch, ::Couchbase::Error::DocumentExists
        raise SimplyCouch::Conflict.new
      end

      def load_document(id)
        raise "Can't load a document without an id (got nil)" if id.nil?
        res = collection.get(id)
        hydrate(res.content, id, res.cas)
      rescue ::Couchbase::Error::DocumentNotFound
        nil
      end

      def destroy_document(document, run_callbacks = true)
        remove = lambda do
          document._deleted = true
          collection.remove(document._id) if document._id
        end
        if run_callbacks
          document.run_callbacks(:destroy) { remove.call }
        else
          remove.call
        end
        document._id = nil
        document._rev = nil
      end

      def delete_document(document)
        collection.remove(document._id) if document._id
      rescue ::Couchbase::Error::DocumentNotFound
        nil
      end

      # --- queries ------------------------------------------------------------

      def view(spec)
        plan = translator.translate(spec) # raises SimplyCouch::UnsupportedView when needed
        result = cluster.query(
          plan.statement,
          ::Couchbase::Options::Query.new(named_parameters: plan.params)
        )
        rows = couch_shaped_rows(plan, result.rows)
        processed = spec.process_results({ 'rows' => rows })
        assign_database(processed)
        processed
      end

      def first(spec)
        spec.view_parameters = spec.view_parameters.merge(limit: 1)
        Array(view(spec)).first
      end

      # --- bulk ---------------------------------------------------------------
      # Couchbase has no _bulk_docs endpoint; these batch KV operations.

      def bulk_load(ids)
        ids = Array(ids).compact
        return [] if ids.empty?
        ids.filter_map { |id| load_document(id) }
      end

      def bulk_save(documents, validate = true)
        documents = Array(documents)
        return { saved: [], invalid: [], failed: [] } if documents.empty?

        invalid = []
        saved   = []
        failed  = []
        now     = Time.now

        documents.each do |document|
          document.database = self
          document.created_at ||= now if document.respond_to?(:created_at) && document.new?
          document.updated_at   = now if document.respond_to?(:updated_at=)

          if validate
            document.errors.clear
            unless valid_document?(document)
              invalid << document
              next
            end
          end

          begin
            persist(document)
            document.send(:clear_changes_information) if document.respond_to?(:clear_changes_information, true)
            saved << document
          rescue ::Couchbase::Error::CouchbaseError => e
            failed << [document, e.message]
          end
        end

        { saved: saved, invalid: invalid, failed: failed }
      end

      def bulk_destroy(documents)
        documents = Array(documents)
        return [] if documents.empty?
        rows = documents.map do |d|
          begin
            collection.remove(d._id) if d._id
            { 'id' => d._id, 'ok' => true }
          rescue ::Couchbase::Error::DocumentNotFound
            { 'id' => d._id, 'error' => 'not_found' }
          end
        end
        documents.each { |d| d._id = nil; d._rev = nil }
        rows
      end

      # --- admin (test / rake) ------------------------------------------------

      def create_database!
        cluster.query("CREATE PRIMARY INDEX IF NOT EXISTS ON #{keyspace}")
        self
      rescue ::Couchbase::Error::CouchbaseError
        self
      end

      def drop_database!
        cluster.query("DELETE FROM #{keyspace}")
      rescue ::Couchbase::Error::CouchbaseError
        nil
      end

      # The fully-qualified, escaped N1QL keyspace for this adapter.
      def keyspace
        "`#{bucket_name}`.`#{scope_name}`.`#{collection_name}`"
      end

      private

      def collection
        @collection ||= cluster.bucket(bucket_name).scope(scope_name).collection(collection_name)
      end

      def translator
        @translator ||= Couchbase::N1qlTranslator.new(keyspace)
      end

      # --- persistence with model callbacks -----------------------------------

      def create_document(document, validate)
        document.database = self
        if validate
          document.errors.clear
          return false if false == document.run_callbacks(:validation) do
            return false if false == document.run_callbacks(:validation_on_create) do
              return false unless valid_document?(document)
            end
          end
        end
        return false if false == document.run_callbacks(:save) do
          return false if false == document.run_callbacks(:create) do
            document._id ||= SecureRandom.uuid
            res = collection.insert(document._id, document.to_hash)
            document._rev = res.cas.to_s
          end
        end
        true
      end

      def update_document(document, validate)
        if validate
          document.errors.clear
          return false if false == document.run_callbacks(:validation) do
            return false if false == document.run_callbacks(:validation_on_update) do
              return false unless valid_document?(document)
            end
          end
        end
        return false if false == document.run_callbacks(:save) do
          return false if false == document.run_callbacks(:update) do
            persist(document) if document.changed?
          end
        end
        true
      end

      # Write without callbacks (shared by update + bulk_save). Uses CAS for the
      # update path so a stale write raises CasMismatch -> SimplyCouch::Conflict.
      def persist(document)
        if document.new?
          document._id ||= SecureRandom.uuid
          res = collection.insert(document._id, document.to_hash)
        else
          opts = ::Couchbase::Options::Replace.new
          opts.cas = document._rev.to_i if document._rev
          res = collection.replace(document._id, document.to_hash, opts)
        end
        document._rev = res.cas.to_s
        document._id
      end

      def valid_document?(document)
        original_errors_hash = document.errors.to_hash
        document.valid?
        original_errors_hash.each do |k, v|
          Array(v).each { |message| document.errors.add(k, message) }
        end
        document.errors.empty?
      end

      # --- result handling ----------------------------------------------------

      def couch_shaped_rows(plan, rows)
        if plan.kind == :count
          value = rows.first && (rows.first['value'] || rows.first.values.first)
          [{ 'value' => value || 0 }]
        else
          rows.map do |row|
            id = row['__id'] || row['_id']
            doc = row.reject { |k, _| k == '__id' }
            doc['_id'] ||= id
            { 'doc' => hydrate(doc, id, doc['_rev']), 'id' => id }
          end
        end
      end

      def hydrate(content, id, rev)
        hash = content.is_a?(Hash) ? content.dup : content
        return content unless hash.is_a?(Hash)
        hash['_id'] ||= id
        hash['_rev'] = rev.to_s unless rev.nil?
        model = SimplyCouch::DocumentCodec.from_hash(hash)
        model.database = self if model.respond_to?(:database=)
        model
      end

      def assign_database(results)
        return unless results.respond_to?(:each)
        results.each { |d| d.database = self if d.respond_to?(:database=) }
      end

      # --- connection ---------------------------------------------------------

      def parse_connection(connection)
        return connection if connection.is_a?(Hash)
        uri = URI.parse(connection.to_s)
        q = URI.decode_www_form(uri.query.to_s).to_h
        host = [uri.host, (":#{uri.port}" if uri.port)].compact.join
        {
          conn_str:   "#{uri.scheme || 'couchbase'}://#{host}",
          user:       uri.user && URI.decode_www_form_component(uri.user),
          password:   uri.password && URI.decode_www_form_component(uri.password),
          bucket:     uri.path.sub(%r{\A/}, ''),
          scope:      q['scope'],
          collection: q['collection']
        }
      end
    end
  end
end

require 'simply_couch/adapters/couchbase/n1ql_translator'
