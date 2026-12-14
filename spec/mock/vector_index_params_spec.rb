# frozen_string_literal: true

require "spec_helper"

# Port of weaviate-python-client/mock_tests/test_vector_index_params.py.
RSpec.describe "vector_index_params (mock)" do
  include_context "mock weaviate"

  q = Weaviate::Classes::Query
  vfs = Weaviate::Classes::Config::VectorFilterStrategy
  uuid = "00000000-0000-0000-0000-000000000001"
  prompt = "Say hi to {name}"

  def capture_requests
    grpc_impl do
      define_method(:requests) { @requests ||= [] }
      define_method(:search) do |req, _call|
        requests << req
        Weaviate::V1::SearchReply.new
      end
    end
    MockGrpcServer.impl
  end

  def connect_1_42
    httpserver.clear
    httpserver.expect_request("/v1/.well-known/ready").respond_with_json({})
    httpserver.expect_request("/v1/meta").respond_with_json({ "version" => "1.42.0" })
    httpserver.expect_request("/v1/nodes").respond_with_json({ "nodes" => [{ "gitHash" => "ABC", "status" => "HEALTHY" }] })
    connect_mock_client
  end

  let!(:service) { capture_requests }
  let(:client) { connect_1_42 }
  let(:collection) { client.collections.use("VectorIndexParamsCollection") }

  after { client.close }

  def only_request
    expect(service.requests.size).to eq(1)
    service.requests[0]
  end

  it "test_query_near_vector_sends_ef" do
    collection.query.near_vector([1.0, 0.0], vector_index_params: q::VectorIndexParams.hnsw(ef: 128))
    req = only_request
    expect(req.has_vector_index_params?).to be(true)
    expect(req.vector_index_params.ef).to eq(128)
  end

  it "test_query_near_vector_default_sends_nothing" do
    collection.query.near_vector([1.0, 0.0])
    expect(only_request.has_vector_index_params?).to be(false)
  end

  it "test_query_hybrid_sends_ef" do
    collection.query.hybrid("cats", vector: q::HybridVector.near_vector([1.0, 0.0]),
                                    vector_index_params: q::VectorIndexParams.hnsw(ef: 32))
    req = only_request
    expect(req.has_hybrid_search?).to be(true)
    expect(req.vector_index_params.ef).to eq(32)
  end

  it "test_generate_near_object_sends_ef" do
    collection.generate.near_object(uuid, single_prompt: prompt, vector_index_params: q::VectorIndexParams.hnsw(ef: 16))
    req = only_request
    expect(req.has_generative?).to be(true)
    expect(req.vector_index_params.ef).to eq(16)
  end

  it "test_query_near_vector_sends_every_hnsw_knob" do
    collection.query.near_vector([1.0, 0.0],
                                 vector_index_params: q::VectorIndexParams.hnsw(ef: 64, filter_strategy: vfs::ACORN))
    req = only_request
    expect(req.vector_index_params.ef).to eq(64)
    expect(req.vector_index_params.has_search_probe?).to be(false)
    expect(req.vector_index_params.filter_strategy).to eq(:FILTER_STRATEGY_ACORN)
    expect(req.vector_index_params_for_targets.size).to eq(0)
  end

  it "test_query_near_vector_mapping_sends_per_target_entries" do
    collection.query.near_vector(
      [1.0, 0.0], target_vector: %w[title body],
                  vector_index_params: { "title" => q::VectorIndexParams.hnsw(ef: 16, filter_strategy: vfs::PATHSEER),
                                         "body" => q::VectorIndexParams.hfresh(search_probe: 4) }
    )
    req = only_request
    expect(req.has_vector_index_params?).to be(false)
    by_target = req.vector_index_params_for_targets.to_h { |e| [e.target, e.params] }
    expect(by_target.keys).to contain_exactly("title", "body")
    expect(by_target["title"].ef).to eq(16)
    expect(by_target["title"].filter_strategy).to eq(:FILTER_STRATEGY_PATHSEER)
    expect(by_target["body"].search_probe).to eq(4)
    expect(by_target["body"].has_ef?).to be(false)
  end

  it "test_generate_hybrid_mapping_sends_per_target_entries" do
    collection.generate.hybrid("cats", vector: q::HybridVector.near_vector([1.0, 0.0]), target_vector: ["title"],
                                       single_prompt: prompt,
                                       vector_index_params: { "title" => q::VectorIndexParams.hnsw(ef: 24) })
    req = only_request
    expect(req.has_generative?).to be(true)
    expect(req.has_hybrid_search?).to be(true)
    expect(req.vector_index_params_for_targets.map { |e| [e.target, e.params.ef] }).to eq([["title", 24]])
  end

  {
    "query.near_vector" => ->(c, p) { c.query.near_vector([1.0, 0.0], vector_index_params: p) },
    "query.near_object" => ->(c, p) { c.query.near_object(uuid, vector_index_params: p) },
    "query.near_text" => ->(c, p) { c.query.near_text("cats", vector_index_params: p) },
    "query.near_image" => ->(c, p) { c.query.near_image("YWJj", vector_index_params: p) },
    "query.near_media" => ->(c, p) { c.query.near_media("YWJj", q::NearMediaType::IMAGE, vector_index_params: p) },
    "query.hybrid" => lambda { |c, p|
      c.query.hybrid("cats", vector: q::HybridVector.near_vector([1.0, 0.0]), vector_index_params: p)
    },
    "generate.near_vector" => lambda { |c, p|
      c.generate.near_vector([1.0, 0.0], single_prompt: prompt, vector_index_params: p)
    },
    "generate.near_object" => ->(c, p) { c.generate.near_object(uuid, single_prompt: prompt, vector_index_params: p) },
    "generate.near_text" => ->(c, p) { c.generate.near_text("cats", single_prompt: prompt, vector_index_params: p) },
    "generate.near_image" => lambda { |c, p|
      c.generate.near_image("YWJj", single_prompt: prompt, vector_index_params: p)
    },
    "generate.near_media" => lambda { |c, p|
      c.generate.near_media("YWJj", q::NearMediaType::IMAGE, single_prompt: prompt, vector_index_params: p)
    },
    "generate.hybrid" => lambda { |c, p|
      c.generate.hybrid("cats", vector: q::HybridVector.near_vector([1.0, 0.0]), single_prompt: prompt,
                                vector_index_params: p)
    }
  }.each do |entry_point, call|
    it "test_every_entry_point_forwards_the_option[#{entry_point}]" do
      call.call(collection, q::VectorIndexParams.hnsw(ef: 48))
      req = only_request
      expect(req.has_vector_index_params?).to be(true)
      expect(req.vector_index_params.ef).to eq(48)
    end
  end

  context "with a server below 1.42" do
    let(:client) { connect_mock_client }

    it "test_old_server_rejected_before_any_request" do
      expect do
        collection.query.near_vector([1.0, 0.0], vector_index_params: q::VectorIndexParams.hnsw(ef: 128))
      end.to raise_error(Weaviate::Exceptions::WeaviateUnsupportedFeatureError)
      expect(service.requests).to eq([])

      collection.query.near_vector([1.0, 0.0])
      expect(service.requests.size).to eq(1)
    end
  end
end
