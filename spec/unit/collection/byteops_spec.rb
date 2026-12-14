# frozen_string_literal: true

# Port of test/collection/test_byteops.py
RSpec.describe Weaviate::Collections::Grpc::ByteOps do
  it "test_decode_float32s" do
    expect(described_class.decode_float32s("".b)).to eq([])
    expect(described_class.decode_float32s("\x00\x00\x80?\x00\x00\x00@\x00\x00\x00\x00".b)).to eq([1.0, 2.0, 0.0])
  end

  it "test_decode_float64s" do
    expect(described_class.decode_float64s("".b)).to eq([])
    bytes = "\x00\x00\x00\x00\x00\x00\xf0?\x00\x00\x00\x00\x00\x00\x00@\x00\x00\x00\x00\x00\x00\x00\x00".b
    expect(described_class.decode_float64s(bytes)).to eq([1.0, 2.0, 0.0])
  end

  it "test_decode_int64s" do
    expect(described_class.decode_int64s("".b)).to eq([])
    expect(described_class.decode_int64s("\x01\x00\x00\x00\x00\x00\x00\x00\x02\x00\x00\x00\x00\x00\x00\x00".b))
      .to eq([1, 2])
  end

  it "round-trips single and multi vectors through Pack/Unpack" do
    grpc = Weaviate::Collections::Grpc
    expect(grpc::Unpack.single(grpc::Pack.single([1.0, 2.5]))).to eq([1.0, 2.5])
    expect(grpc::Unpack.multi(grpc::Pack.multi([[1.0, 2.0], [3.0, 4.0]]))).to eq([[1.0, 2.0], [3.0, 4.0]])
    packing = grpc::Pack.parse_single_or_multi_vec([[1.0], [2.0]])
    expect(packing.type_).to eq(:VECTOR_TYPE_MULTI_FP32)
  end

  {
    "empty-outer" => [[], "must not be empty"],
    "empty-inner" => [[[]], "must not contain empty vectors"],
    "ragged" => [[[1.0, 2.0], [3.0]], "consistent dimensions. Expected dimension 2, got 1"]
  }.each do |label, (vector, message)|
    it "test_multi_vector_pack_rejects_invalid_vectors[#{label}]" do
      expect { Weaviate::Collections::Grpc::Pack.multi(vector) }
        .to raise_error(Weaviate::Exceptions::WeaviateInvalidInputError, /#{Regexp.escape(message)}/)
    end
  end

  {
    "valid-list" => [[[1.0, 2.0], [3.0, 4.0]], nil],
    "ragged" => [[[1.0, 2.0], [3.0]], /consistent dimensions/],
    "empty-first" => [[[], [1.0, 2.0]], /must not contain empty vectors/]
  }.each do |label, (vector, message)|
    it "test_query_requests_validate_multi_vectors[#{label}]" do
      grpc = Weaviate::Collections::Grpc
      query = grpc::QueryGRPC.new(weaviate_version: Weaviate::ServerVersion.from_string("1.32.0"),
                                  name: "TestCollection", tenant: nil, consistency_level: nil, validate_arguments: true)

      if message
        expect { query.near_vector(near_vector: vector) }
          .to raise_error(Weaviate::Exceptions::WeaviateInvalidInputError, message)
        expect { query.hybrid(query: nil, vector: vector) }
          .to raise_error(Weaviate::Exceptions::WeaviateInvalidInputError, message)
      else
        near_vector = query.near_vector(near_vector: vector).near_vector.vectors.first
        hybrid_vector = query.hybrid(query: nil, vector: vector).hybrid_search.vectors.first
        [near_vector, hybrid_vector].each do |packed|
          expect(packed.type).to eq(:VECTOR_TYPE_MULTI_FP32)
          expect(grpc::Unpack.multi(packed.vector_bytes)).to eq(vector)
        end
      end
    end
  end
end
