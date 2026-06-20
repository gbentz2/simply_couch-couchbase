# frozen_string_literal: true

module SimplyCouch
  module Adapters
    class Couchbase < SimplyCouch::Adapter
      # Translates simply_couch's structured view specs into N1QL / SQL++.
      #
      # simply_couch describes a query as a spec object carrying the model class,
      # the keyed property (`options[:key]`), and CouchDB view parameters
      # (key/keys/startkey/endkey/limit/skip/descending/reduce). The couchrest
      # backend renders that to a JavaScript map/reduce; here we render the SAME
      # structured fields to N1QL instead — we never parse the generated JS.
      #
      # Supported: ModelViewSpec and DeletedModelViewSpec (the all_documents /
      # find_by_* / count backbone). Views whose map is hand-written JavaScript
      # (`:type => :custom` / `:raw`, used by associations) and PropertiesViewSpec
      # cannot be expressed generically and raise SimplyCouch::UnsupportedView —
      # supply an explicit N1QL query for those.
      class N1qlTranslator
        # value object: a translated query
        Plan = Struct.new(:statement, :params, :kind, keyword_init: true)

        SUPPORTED_SPECS = %w[
          SimplyCouch::Model::View::ModelViewSpec
          SimplyCouch::Model::Views::DeletedModelViewSpec
        ].freeze

        def initialize(keyspace, alias_name: 'c')
          @keyspace = keyspace      # e.g. "`travel`.`inventory`.`widgets`"
          @c = alias_name
        end

        def translatable?(spec)
          SUPPORTED_SPECS.include?(spec.class.name) && spec.options[:conditions].nil?
        end

        # spec -> Plan. Raises SimplyCouch::UnsupportedView for anything we can't
        # express as a deterministic N1QL query.
        def translate(spec)
          unless translatable?(spec)
            raise SimplyCouch::UnsupportedView,
              "#{spec.class.name} (view #{spec.view_name.inspect}) cannot be auto-translated " \
              "to N1QL. Provide an explicit query for custom/raw/properties views."
          end

          params = { 'ruby_class' => spec.klass.name }
          where  = ["#{col}.`ruby_class` = $ruby_class"]
          where << soft_delete_filter(spec) if deleted_spec?(spec)

          vp     = spec.view_parameters
          keyexp = key_expression(spec.options[:key])
          where.concat(key_filters(keyexp, vp, params))

          if vp[:reduce]
            count_plan(where)
          else
            doc_plan(where, keyexp, vp)
          end
        end

        private

        def col
          "`#{@c}`"
        end

        def count_plan(where)
          Plan.new(
            statement: "SELECT COUNT(*) AS `value` FROM #{@keyspace} AS #{col} WHERE #{where.join(' AND ')}",
            params: @params_acc,
            kind: :count
          )
        end

        def doc_plan(where, keyexp, vp)
          sql = +"SELECT #{col}.*, META(#{col}).id AS `__id` FROM #{@keyspace} AS #{col} WHERE #{where.join(' AND ')}"
          if keyexp && order_clause(keyexp, vp)
            sql << " ORDER BY #{order_clause(keyexp, vp)}"
          end
          sql << " LIMIT #{Integer(vp[:limit])}"  if vp[:limit]
          sql << " OFFSET #{Integer(vp[:skip])}"  if vp[:skip]
          Plan.new(statement: sql, params: @params_acc, kind: :docs)
        end

        # Build the N1QL expression for the keyed property.
        #   :title          -> `c`.`title`
        #   [:a, :b]         -> [`c`.`a`, `c`.`b`]
        #   nil              -> nil (no key)
        def key_expression(key)
          case key
          when nil   then nil
          when Array then '[' + key.map { |k| field(k) }.join(', ') + ']'
          else field(key)
          end
        end

        def field(name)
          "#{col}.`#{name}`"
        end

        # Equality / IN / range filters derived from the view parameters.
        # Accumulates named parameters into @params_acc.
        def key_filters(keyexp, vp, params)
          @params_acc = params
          return [] unless keyexp
          filters = []

          if vp.key?(:key)
            @params_acc['key'] = vp[:key]
            filters << "#{keyexp} = $key"
          elsif vp.key?(:keys)
            @params_acc['keys'] = vp[:keys]
            filters << "#{keyexp} IN $keys"
          else
            # range: CouchDB reverses start/end meaning under descending
            low_key, high_key = vp[:descending] ? %i[endkey startkey] : %i[startkey endkey]
            if vp.key?(low_key)
              @params_acc['startkey'] = vp[low_key]
              filters << "#{keyexp} >= $startkey"
            end
            if vp.key?(high_key)
              @params_acc['endkey'] = vp[high_key]
              filters << "#{keyexp} <= $endkey"
            end
          end
          filters
        end

        def order_clause(keyexp, vp)
          "#{keyexp} #{vp[:descending] ? 'DESC' : 'ASC'}"
        end

        def deleted_spec?(spec)
          spec.class.name == 'SimplyCouch::Model::Views::DeletedModelViewSpec'
        end

        def soft_delete_filter(spec)
          attr = spec.klass.soft_delete_attribute
          "(#{col}.`#{attr}` IS MISSING OR #{col}.`#{attr}` IS NULL)"
        end
      end
    end
  end
end
