# frozen_string_literal: true

require "spec_helper"

# Port of weaviate-python-client/test/collection/test_vector_index_params.py.
RSpec.describe "vector_index_params" do
  q = Weaviate::Classes::Query
  vfs = Weaviate::Classes::Config::VectorFilterStrategy
  uuid = "00000000-0000-0000-0000-000000000001"
  default_version = "1.42.0"

  def builder(version = "1.42.0", validate_arguments: true)
    Weaviate::Collections::Grpc::QueryGRPC.new(
      weaviate_version: Weaviate::ServerVersion.from_string(version), name: "Dummy", tenant: nil,
      consistency_level: nil, validate_arguments: validate_arguments
    )
  end

  def bytes(req) = Weaviate::V1::SearchRequest.encode(req)

  vector_searches = {
    "near_vector" => ->(b, kw) { b.near_vector(near_vector: [1.0, 0.0, 0.0], **kw) },
    "near_object" => ->(b, kw) { b.near_object(near_object: uuid, **kw) },
    "near_text" => ->(b, kw) { b.near_text(near_text: "cats", **kw) },
    "near_media" => ->(b, kw) { b.near_media(media: "YWJj", type_: "image", **kw) },
    "hybrid_bm25_and_vector" => lambda { |b, kw|
      b.hybrid(query: "cats", vector: q::HybridVector.near_vector([1.0, 0.0, 0.0]), **kw)
    },
    "hybrid_query_only" => ->(b, kw) { b.hybrid(query: "cats", **kw) }
  }

  vector_searches.each do |id, build|
    it "test_ef_is_sent_when_given[#{id}]" do
      req = build.call(builder, { vector_index_params: q::VectorIndexParams.hnsw(ef: 64) })
      expect(req.has_vector_index_params?).to be(true)
      expect(req.vector_index_params.has_ef?).to be(true)
      expect(req.vector_index_params.ef).to eq(64)
    end

    it "test_field_absent_when_not_given[#{id}]" do
      expect(build.call(builder, {}).has_vector_index_params?).to be(false)
    end

    it "test_none_is_byte_identical_to_omitting[#{id}]" do
      expect(bytes(build.call(builder, { vector_index_params: nil }))).to eq(bytes(build.call(builder, {})))
    end

    it "test_rejected_on_servers_without_the_feature[#{id}]" do
      expect do
        build.call(builder("1.41.0"), { vector_index_params: q::VectorIndexParams.hnsw(ef: 64) })
      end.to raise_error(Weaviate::Exceptions::WeaviateUnsupportedFeatureError, /1\.42\.0/)
    end

    it "test_mapping_becomes_per_target_entries_and_no_request_wide_field[#{id}]" do
      req = build.call(builder, { vector_index_params: { "title" => q::VectorIndexParams.hnsw(ef: 16),
                                                         "body" => q::VectorIndexParams.hfresh(search_probe: 4) } })
      expect(req.has_vector_index_params?).to be(false)
      by_target = req.vector_index_params_for_targets.to_h { |e| [e.target, e.params] }
      expect(by_target.keys).to contain_exactly("title", "body")
      expect(by_target["title"].ef).to eq(16)
      expect(by_target["title"].has_search_probe?).to be(false)
      expect(by_target["body"].search_probe).to eq(4)
      expect(by_target["body"].has_ef?).to be(false)
    end

    ["1.41.0", "1.42.0"].each do |version|
      it "test_empty_mapping_behaves_like_none[#{id}-#{version}]" do
        empty = build.call(builder(version), { vector_index_params: {} })
        expect(empty.has_vector_index_params?).to be(false)
        expect(empty.vector_index_params_for_targets.size).to eq(0)
        expect(bytes(empty)).to eq(bytes(build.call(builder(version), {})))
      end
    end
  end

  def near(params, builder_ = builder, **kw)
    builder_.near_vector(near_vector: [1.0, 0.0, 0.0], vector_index_params: params, **kw)
  end

  it "test_params_without_fields_send_an_empty_message" do
    req = near(q::VectorIndexParams.hnsw)
    expect(req.has_vector_index_params?).to be(true)
    expect(req.vector_index_params.has_ef?).to be(false)
    expect(req.vector_index_params.has_search_probe?).to be(false)
    expect(req.vector_index_params.has_filter_strategy?).to be(false)
    expect(req.vector_index_params_for_targets.size).to eq(0)
  end

  it "test_explicit_zero_is_sent_as_zero" do
    req = near(q::VectorIndexParams.hnsw(ef: 0))
    expect(req.vector_index_params.has_ef?).to be(true)
    expect(req.vector_index_params.ef).to eq(0)
  end

  it "test_ef_below_limit_is_sent_unchanged" do
    req = near(q::VectorIndexParams.hnsw(ef: 2), limit: 10)
    expect(req.limit).to eq(10)
    expect(req.vector_index_params.ef).to eq(2)
  end

  it "test_other_fields_untouched_by_ef" do
    with_ef = near(q::VectorIndexParams.hnsw(ef: 64), limit: 5)
    without = builder.near_vector(near_vector: [1.0, 0.0, 0.0], limit: 5)
    with_ef.clear_vector_index_params
    expect(bytes(with_ef)).to eq(bytes(without))
  end

  [{ "ef" => 64 }, 64, "64", [64]].each do |bad|
    it "test_wrong_type_rejected_client_side[#{bad.inspect}]" do
      expect { near(bad) }.to raise_error(Weaviate::Exceptions::WeaviateInvalidInputError)
    end
  end

  { "negative" => -1, "above-uint32" => 2**32, "bool" => true, "str" => "64", "float" => 1.5,
    "integral-float" => 64.0 }.each do |id, bad|
    it "test_ef_must_be_a_uint32[#{id}]" do
      expect { q::VectorIndexParams.hnsw(ef: bad) }.to raise_error(q::ValidationError)
    end
  end

  [[:ef, -5], [:ef, 2**32], [:ef, "64"], [:search_probe, -1], [:search_probe, 1.5],
   [:filter_strategy, "ACORN"]].each do |field, bad|
    it "test_assignment_is_validated[#{field}-#{bad.inspect}]" do
      params = q::VectorIndexParams.hnsw(ef: 1)
      expect { params.public_send(:"#{field}=", bad) }.to raise_error(q::ValidationError)
      expect(params).to eq(q::VectorIndexParams.hnsw(ef: 1))
    end
  end

  it "test_valid_assignment_is_sent" do
    params = q::VectorIndexParams.hnsw(ef: 1)
    params.ef = 64
    params.filter_strategy = vfs::ACORN
    req = near(params)
    expect(req.vector_index_params.ef).to eq(64)
    expect(req.vector_index_params.filter_strategy).to eq(:FILTER_STRATEGY_ACORN)
  end

  it "test_unknown_field_assignment_rejected" do
    expect { q::VectorIndexParams.hnsw.efConstruction = 3 }.to raise_error(NoMethodError)
  end

  it "test_uint32_max_is_sent_for_the_server_to_reject" do
    expect(near(q::VectorIndexParams.hnsw(ef: (2**32) - 1)).vector_index_params.ef).to eq((2**32) - 1)
  end

  it "test_unknown_params_rejected" do
    expect { q::VectorIndexParamsInternal.new(efConstruction: 3) }.to raise_error(ArgumentError)
  end

  it "test_not_offered_on_keyword_only_searches" do
    expect do
      builder.bm25(query: "cats", vector_index_params: q::VectorIndexParams.hnsw(ef: 64))
    end.to raise_error(ArgumentError)
    expect { builder.get(vector_index_params: q::VectorIndexParams.hnsw(ef: 64)) }.to raise_error(ArgumentError)
  end

  it "test_mapping_rejected_on_servers_without_the_feature" do
    expect do
      near({ "title" => q::VectorIndexParams.hnsw(ef: 64) }, builder("1.41.0"))
    end.to raise_error(Weaviate::Exceptions::WeaviateUnsupportedFeatureError, /1\.42\.0/)
  end

  it "test_old_server_fine_without_the_option" do
    expect(builder("1.41.0").near_vector(near_vector: [1.0, 0.0, 0.0]).has_vector_index_params?).to be(false)
  end

  it "test_release_candidate_of_minimum_version_accepted" do
    expect(near(q::VectorIndexParams.hnsw(ef: 64), builder("1.42.0-rc.0")).vector_index_params.ef).to eq(64)
  end

  it "test_all_fields_are_sent_together" do
    params = near(q::VectorIndexParamsInternal.new(ef: 64, search_probe: 8, filter_strategy: vfs::ACORN))
             .vector_index_params
    expect(params.ef).to eq(64)
    expect(params.search_probe).to eq(8)
    expect(params.filter_strategy).to eq(:FILTER_STRATEGY_ACORN)
  end

  it "test_search_probe_alone_leaves_hnsw_fields_unset" do
    params = near(q::VectorIndexParams.hfresh(search_probe: 3)).vector_index_params
    expect(params.has_search_probe?).to be(true)
    expect(params.search_probe).to eq(3)
    expect(params.has_ef?).to be(false)
    expect(params.has_filter_strategy?).to be(false)
  end

  { "sweeping" => :FILTER_STRATEGY_SWEEPING, "acorn" => :FILTER_STRATEGY_ACORN,
    "pathseer" => :FILTER_STRATEGY_PATHSEER, vfs::SWEEPING => :FILTER_STRATEGY_SWEEPING,
    vfs::ACORN => :FILTER_STRATEGY_ACORN, vfs::PATHSEER => :FILTER_STRATEGY_PATHSEER }.each do |name, expected|
    it "test_filter_strategy_maps_to_enum[#{name}]" do
      req = near(q::VectorIndexParams.hnsw(filter_strategy: name))
      expect(req.vector_index_params.has_filter_strategy?).to be(true)
      expect(req.vector_index_params.filter_strategy).to eq(expected)
    end
  end

  ["ACORN", "Acorn", "unspecified", "", 1, true].each do |bad|
    it "test_unknown_filter_strategy_rejected_client_side[#{bad.inspect}]" do
      expect { q::VectorIndexParams.hnsw(filter_strategy: bad) }.to raise_error(q::ValidationError)
    end
  end

  { "negative" => -1, "above-uint32" => 2**32, "bool" => true, "str" => "8", "float" => 1.5 }.each do |id, bad|
    it "test_search_probe_must_be_a_uint32[#{id}]" do
      expect { q::VectorIndexParams.hfresh(search_probe: bad) }.to raise_error(q::ValidationError)
    end
  end

  it "test_hnsw_constructor_sets_only_hnsw_knobs" do
    params = q::VectorIndexParams.hnsw(ef: 32, filter_strategy: vfs::PATHSEER)
    expect(params).to eq(q::VectorIndexParamsInternal.new(ef: 32, filter_strategy: vfs::PATHSEER))
    expect(params.search_probe).to be_nil
    expect(q::VectorIndexParams.hnsw).to eq(q::VectorIndexParamsInternal.new)
  end

  it "test_hfresh_constructor_sets_only_search_probe" do
    params = q::VectorIndexParams.hfresh(search_probe: 12)
    expect(params).to eq(q::VectorIndexParamsInternal.new(search_probe: 12))
    expect(params.ef).to be_nil
    expect(params.filter_strategy).to be_nil
    expect(q::VectorIndexParams.hfresh).to eq(q::VectorIndexParamsInternal.new)
  end

  it "test_cannot_be_instantiated_directly" do
    expect { q::VectorIndexParams.new }.to raise_error(TypeError, /VectorIndexParams\.hnsw/)
    expect { q::VectorIndexParams.new(ef: 1) }.to raise_error(TypeError, /VectorIndexParams\.hnsw/)
    expect { q::VectorIndexParams.hnsw(search_probe: 1) }.to raise_error(ArgumentError)
    expect { q::VectorIndexParams.hfresh(ef: 1) }.to raise_error(ArgumentError)
    expect { q::VectorIndexParams.hnsw(1) }.to raise_error(ArgumentError)
  end

  it "test_no_dynamic_constructor" do
    expect(q::VectorIndexParams).not_to respond_to(:dynamic)
  end

  [-1, "32", 1.5].each do |bad|
    it "test_constructors_validate_like_the_class[#{bad.inspect}]" do
      expect { q::VectorIndexParams.hnsw(ef: bad) }.to raise_error(q::ValidationError)
      expect { q::VectorIndexParams.hfresh(search_probe: bad) }.to raise_error(q::ValidationError)
    end
  end

  it "test_mapping_preserves_insertion_order" do
    req = near({ "c" => q::VectorIndexParams.hnsw(ef: 3), "a" => q::VectorIndexParams.hnsw(ef: 1),
                 "b" => q::VectorIndexParams.hnsw(ef: 2) })
    expect(req.vector_index_params_for_targets.map(&:target)).to eq(%w[c a b])
  end

  it "accepts Symbol target vector names" do
    req = near({ title: q::VectorIndexParams.hnsw(ef: 3) })
    expect(req.vector_index_params_for_targets.map(&:target)).to eq(["title"])
  end

  it "test_mapping_entry_sets_only_its_fields" do
    entries = near({ "title" => q::VectorIndexParams.hnsw(filter_strategy: vfs::SWEEPING) })
              .vector_index_params_for_targets
    expect(entries.size).to eq(1)
    expect(entries[0].target).to eq("title")
    expect(entries[0].params.filter_strategy).to eq(:FILTER_STRATEGY_SWEEPING)
    expect(entries[0].params.has_ef?).to be(false)
    expect(entries[0].params.has_search_probe?).to be(false)
  end

  it "test_mapping_entry_with_nothing_set_is_sent" do
    entries = near({ "title" => q::VectorIndexParams.hnsw }).vector_index_params_for_targets
    expect(entries.size).to eq(1)
    expect(entries[0].target).to eq("title")
    expect(entries[0].has_params?).to be(true)
  end

  it "test_target_names_are_not_validated_client_side" do
    req = near({ "not_a_target" => q::VectorIndexParams.hnsw(ef: 8) }, target_vector: ["title"])
    expect(req.vector_index_params_for_targets[0].target).to eq("not_a_target")
  end

  { "dict-value" => { "title" => { "ef" => 64 } }, "int-value" => { "title" => 64 },
    "none-value" => { "title" => nil }, "int-key" => { 1 => q::VectorIndexParams.hnsw(ef: 64) },
    "none-key" => { nil => q::VectorIndexParams.hnsw(ef: 64) } }.each do |id, bad|
    it "test_mapping_with_wrong_types_rejected_client_side[#{id}]" do
      expect { near(bad) }.to raise_error(Weaviate::Exceptions::WeaviateInvalidInputError, /vector_index_params/)
    end
  end

  { "list" => [q::VectorIndexParams.hnsw(ef: 64)], "empty-list" => [], "int" => 64, "str" => "title",
    "dict-of-fields" => { "ef" => 64 } }.each do |id, bad|
    ["1.41.0", "1.42.0"].each do |version|
      it "test_wrong_type_rejected_without_argument_validation[#{version}-#{id}]" do
        expect do
          near(bad, builder(version, validate_arguments: false))
        end.to raise_error(Weaviate::Exceptions::WeaviateInvalidInputError, /vector_index_params/)
      end
    end
  end

  it "test_mapping_other_fields_untouched" do
    with_params = near({ "title" => q::VectorIndexParams.hnsw(ef: 64) }, limit: 5, target_vector: %w[title body])
    without = builder.near_vector(near_vector: [1.0, 0.0, 0.0], limit: 5, target_vector: %w[title body])
    with_params.clear_vector_index_params_for_targets
    expect(bytes(with_params)).to eq(bytes(without))
  end

  it "test_public_types_are_exported" do
    expect(q::VectorIndexParamsReturn).to be(q::VectorIndexParamsInternal)
    expect(defined?(q::VectorIndexParams)).to eq("constant")
  end

  it "uses the default version constant" do
    expect(Weaviate::Collections::Grpc::QueryGRPC::VECTOR_INDEX_PARAMS_MIN_VERSION.join(".")).to eq(default_version)
  end
end
