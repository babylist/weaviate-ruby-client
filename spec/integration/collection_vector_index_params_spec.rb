# frozen_string_literal: true

# Port of weaviate-python-client/integration/test_collection_vector_index_params.py
RSpec.describe "collection vector_index_params", :integration do
  let(:cfg) { Weaviate::Classes::Config }
  let(:q) { Weaviate::Classes::Query }
  let(:data) { Weaviate::Classes::Data }

  def skip_if_unsupported!
    skip_unless_version!(client_factory, 1, 42, 0, "vector_index_params")
  end

  def vector_collection(index_config, objects)
    skip_if_unsupported!
    collection = collection_factory(
      properties: [cfg::Property.new(name: "text", data_type: cfg::DataType::TEXT)],
      vector_config: cfg::Configure::Vectors.self_provided(vector_index_config: index_config)
    )
    collection.data.insert_many(objects)
    collection
  end

  def hnsw_collection(n = 50)
    vector_collection(cfg::Configure::VectorIndex.hnsw, (0...n).map do |i|
      data::DataObject.new(properties: { "text" => "obj-#{i}" }, vector: [1.0, i.to_f / n, (i % 7).to_f])
    end)
  end

  it "test_near_vector_ef_below_limit_is_floored_by_server" do
    collection = hnsw_collection
    baseline = collection.query.near_vector([1.0, 0.5, 3.0], limit: 10).objects
    with_ef = collection.query.near_vector([1.0, 0.5, 3.0], limit: 10,
                                                            vector_index_params: q::VectorIndexParams.hnsw(ef: 1)).objects
    expect(with_ef.length).to eq(10)
    expect(with_ef.map(&:uuid)).to match_array(baseline.map(&:uuid))
  end

  it "test_near_vector_high_ef_matches_default" do
    collection = hnsw_collection
    baseline = collection.query.near_vector([1.0, 0.2, 1.0], limit: 5).objects
    with_ef = collection.query.near_vector([1.0, 0.2, 1.0], limit: 5,
                                                            vector_index_params: q::VectorIndexParams.hnsw(ef: 512)).objects
    expect(with_ef.map(&:uuid)).to eq(baseline.map(&:uuid))
  end

  it "test_near_object_accepts_vector_index_params" do
    collection = hnsw_collection
    anchor = collection.query.fetch_objects(limit: 1).objects.first.uuid
    res = collection.query.near_object(anchor, limit: 3, vector_index_params: q::VectorIndexParams.hnsw(ef: 64))
    expect(res.objects.length).to eq(3)
    expect(res.objects[0].uuid).to eq(anchor)
  end

  it "test_hybrid_accepts_vector_index_params" do
    collection = hnsw_collection
    res = collection.query.hybrid("obj", vector: q::HybridVector.near_vector([1.0, 0.5, 3.0]), alpha: 0.5, limit: 5,
                                         vector_index_params: q::VectorIndexParams.hnsw(ef: 64))
    expect(res.objects.length).to eq(5)
  end

  it "test_ef_above_server_cap_is_rejected" do
    collection = hnsw_collection(5)
    expect do
      collection.query.near_vector([1.0, 0.0, 0.0], vector_index_params: q::VectorIndexParams.hnsw(ef: 10_000_001))
    end.to raise_error(Weaviate::Exceptions::WeaviateQueryError, /HNSW_MAX_SEARCH_EF/)
  end

  it "test_flat_index_ignores_vector_index_params" do
    collection = vector_collection(cfg::Configure::VectorIndex.flat, (0...5).map do |i|
      data::DataObject.new(properties: { "text" => i.to_s }, vector: [1.0, i.to_f])
    end)
    res = collection.query.near_vector([1.0, 0.0], limit: 2, vector_index_params: q::VectorIndexParams.hnsw(ef: 7))
    expect(res.objects.length).to eq(2)
  end

  it "rejects the option on servers below 1.42" do
    client = client_factory
    skip("server supports vector_index_params") if client.connection.weaviate_version.is_at_least(1, 42, 0)

    collection = collection_factory(vector_config: cfg::Configure::Vectors.self_provided)
    expect do
      collection.query.near_vector([1.0, 0.0], vector_index_params: q::VectorIndexParams.hnsw(ef: 64))
    end.to raise_error(Weaviate::Exceptions::WeaviateUnsupportedFeatureError)
  end
end
