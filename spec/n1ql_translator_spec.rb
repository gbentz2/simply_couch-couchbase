# frozen_string_literal: true
#
# Pure unit tests for the view-spec -> N1QL translation. No Couchbase SDK and no
# live server required: we load only the translator (not the adapter, which
# requires the SDK) and assert on the generated statements + bound parameters.

require 'simply_couch'
require 'simply_couch/adapters/couchbase/n1ql_translator'

class TranslatorWidget
  include SimplyCouch::Model
  property :title
  property :score, type: Integer
  enable_soft_delete
end

RSpec.describe SimplyCouch::Adapters::Couchbase::N1qlTranslator do
  KEYSPACE = '`b`.`s`.`widgets`'

  subject(:translator) { described_class.new(KEYSPACE) }

  def model_spec(view_name, options, view_parameters)
    SimplyCouch::Model::View::ModelViewSpec.new(TranslatorWidget, view_name, options, view_parameters)
  end

  def deleted_spec(view_parameters)
    SimplyCouch::Model::Views::DeletedModelViewSpec.new(TranslatorWidget, :alive, {}, view_parameters)
  end

  describe 'document queries' do
    it 'filters by ruby_class and selects the document + meta id' do
      plan = translator.translate(model_spec(:all, { key: :created_at }, {}))
      expect(plan.kind).to eq(:docs)
      expect(plan.statement).to include('SELECT `c`.*, META(`c`).id AS `__id`')
      expect(plan.statement).to include('FROM `b`.`s`.`widgets` AS `c`')
      expect(plan.statement).to include('`c`.`ruby_class` = $ruby_class')
      expect(plan.statement).to include('ORDER BY `c`.`created_at` ASC')
      expect(plan.params).to eq('ruby_class' => 'TranslatorWidget')
    end

    it 'translates an equality key (find_by) into a bound parameter' do
      plan = translator.translate(model_spec(:by_title, { key: :title }, { key: 'hello' }))
      expect(plan.statement).to include('`c`.`title` = $key')
      expect(plan.params).to eq('ruby_class' => 'TranslatorWidget', 'key' => 'hello')
    end

    it 'translates a composite (array) key' do
      plan = translator.translate(model_spec(:by_two, { key: %i[title score] }, { key: %w[a 1] }))
      expect(plan.statement).to include('[`c`.`title`, `c`.`score`] = $key')
    end

    it 'translates a :keys IN list' do
      plan = translator.translate(model_spec(:by_titles, { key: :title }, { keys: %w[a b] }))
      expect(plan.statement).to include('`c`.`title` IN $keys')
      expect(plan.params['keys']).to eq(%w[a b])
    end

    it 'translates an ascending start/end range' do
      plan = translator.translate(model_spec(:range, { key: :score }, { startkey: 1, endkey: 5 }))
      expect(plan.statement).to include('`c`.`score` >= $startkey')
      expect(plan.statement).to include('`c`.`score` <= $endkey')
      expect(plan.params).to include('startkey' => 1, 'endkey' => 5)
    end

    it 'swaps start/end under descending (CouchDB collation semantics)' do
      plan = translator.translate(model_spec(:range, { key: :score }, { descending: true, startkey: 5, endkey: 1 }))
      expect(plan.statement).to include('ORDER BY `c`.`score` DESC')
      # startkey(5) is the high bound, endkey(1) the low bound under descending
      expect(plan.params).to include('startkey' => 1, 'endkey' => 5)
    end

    it 'applies limit and skip' do
      plan = translator.translate(model_spec(:all, { key: :created_at }, { limit: 10, skip: 3 }))
      expect(plan.statement).to include('LIMIT 10')
      expect(plan.statement).to include('OFFSET 3')
    end
  end

  describe 'count queries (reduce)' do
    it 'becomes SELECT COUNT(*)' do
      plan = translator.translate(model_spec(:count, { key: :title }, { reduce: true }))
      expect(plan.kind).to eq(:count)
      expect(plan.statement).to include('SELECT COUNT(*) AS `value`')
      expect(plan.statement).to include('`c`.`ruby_class` = $ruby_class')
      expect(plan.statement).not_to include('META')
    end
  end

  describe 'soft delete' do
    it 'adds a not-deleted predicate' do
      plan = translator.translate(deleted_spec(reduce: false))
      expect(plan.statement).to include('`c`.`deleted_at` IS MISSING OR `c`.`deleted_at` IS NULL')
    end
  end

  describe 'untranslatable views' do
    it 'raises UnsupportedView when the view carries a raw JS condition' do
      spec = model_spec(:cond, { key: :title, conditions: 'doc.completed == true' }, {})
      expect { translator.translate(spec) }.to raise_error(SimplyCouch::UnsupportedView)
    end

    it 'is not translatable for custom/properties specs' do
      props = SimplyCouch::Model::View::PropertiesViewSpec.new(
        TranslatorWidget, :slim, { key: :title, properties: [:title] }, {}
      )
      expect(translator.translatable?(props)).to eq(false)
      expect { translator.translate(props) }.to raise_error(SimplyCouch::UnsupportedView)
    end
  end
end
