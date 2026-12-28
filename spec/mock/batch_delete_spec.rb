# frozen_string_literal: true

require "spec_helper"

RSpec.describe "batch delete (mock)" do
  include_context "mock weaviate"

  let(:filter) { Weaviate::Classes::Query::Filter.by_property("name").equal("x") }

  {
    "limit set" => [6, 5, 5],
    "limit of zero is kept" => [3, 0, 0],
    "limit unset gives nil" => [2, 2, nil]
  }.each do |id, (matches, successful, limit)|
    [false, true].each do |verbose|
      it "test_delete_many_limit_sync[#{id}, verbose: #{verbose}]" do
        objects = if verbose
                    Array.new(successful) do
                      Weaviate::V1::BatchDeleteObject.new(uuid: SecureRandom.random_bytes(16), successful: true)
                    end
                  else
                    []
                  end
        fields = { failed: 0, matches: matches, successful: successful, objects: objects, limit: limit }.compact
        reply = Weaviate::V1::BatchDeleteReply.new(**fields)
        grpc_impl { define_method(:batch_delete) { |_req, _call| reply } }

        connect_mock_client do |client|
          ret = client.collections.use("Test").data.delete_many(where: filter, verbose: verbose)

          expect(ret.matches).to eq(matches)
          expect(ret.successful).to eq(successful)
          expect(ret.failed).to eq(0)
          expect(ret.limit).to eq(limit)
          if verbose
            expect(ret.objects.length).to eq(successful)
          else
            expect(ret.objects).to be_nil
          end
        end
      end
    end
  end
end
