# frozen_string_literal: true

require "set"

RSpec.describe Weaviate::Collections::Grpc::QueryGRPC do
  let(:query) do
    described_class.new(weaviate_version: Weaviate::ServerVersion.from_string("1.36.0"),
                        name: "Dummy", tenant: nil, consistency_level: nil, validate_arguments: true)
  end
  let(:classes) { Weaviate::Classes::Query }

  { array: ->(items) { items }, set: ->(items) { Set.new(items) }, enumerator: ->(items) { items.each } }.each do |id, sequence|
    it "test_return_properties_sequences[#{id}]" do
      author = classes::QueryNested.new(name: "author", properties: sequence.call(%w[first last]))
      request = query.get(return_properties: sequence.call(["title", author]))

      expect(request.properties.non_ref_properties.to_a).to eq(["title"])
      expect(request.properties.object_properties.length).to eq(1)
      expect(request.properties.object_properties.first.primitive_properties.to_a).to contain_exactly("first", "last")
    end

    it "test_return_references_sequences[#{id}]" do
      nested = classes::QueryReference.new(link_on: "editor")
      writer = classes::QueryReference.new(link_on: "writer", return_properties: sequence.call(["name"]),
                                          return_references: sequence.call([nested]))
      request = query.get(return_references: sequence.call([writer]))

      expect(request.properties.ref_properties.length).to eq(1)
      reference = request.properties.ref_properties.first
      expect(reference.reference_property).to eq("writer")
      expect(reference.properties.non_ref_properties.to_a).to eq(["name"])
      expect(reference.properties.ref_properties.first.reference_property).to eq("editor")
    end
  end

  it "keeps scalar property names whole" do
    author = classes::QueryNested.new(name: "author", properties: "first")
    expect(query.get(return_properties: "title").properties.non_ref_properties.to_a).to eq(["title"])
    expect(query.get(return_properties: author).properties.object_properties.first.primitive_properties.to_a)
      .to eq(["first"])
  end

  it "distinguishes an empty sequence from default property selection" do
    expect(query.get.properties).to be_nil
    request = query.get(return_properties: Set.new, return_references: [].each)

    expect(request.properties.return_all_nonref_properties).to be(false)
    expect(request.properties.non_ref_properties).to be_empty
    expect(request.properties.ref_properties).to be_empty
  end

  it "rejects hashes and invalid members instead of treating them as selections" do
    { return_properties: [{}, Set[1]], return_references: [{ "name" => "writer" }, Set["writer"]] }.each do |key, inputs|
      inputs.each do |input|
        expect { query.get(**{ key => input }) }
          .to raise_error(Weaviate::Exceptions::WeaviateInvalidInputError, /#{key}/)
      end
    end
  end
end
