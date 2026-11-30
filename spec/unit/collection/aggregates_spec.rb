# frozen_string_literal: true

# Port of test/collection/test_aggregates.py
RSpec.describe Weaviate::Collections::Aggregate::AggregateCollection do
  let(:connection) do
    con = Weaviate::Connect::Connection.new(
      connection_params: Weaviate::Connect::ConnectionParams.from_url("http://localhost:8080", 50_051)
    )
    con.instance_variable_set(:@connected, true)
    con
  end

  let(:aggregate) do
    described_class.new(connection: connection, name: "dummy", consistency_level: nil, tenant: nil,
                        validate_arguments: true)
  end

  def expect_invalid(&block)
    expect(&block).to raise_error(Weaviate::Exceptions::WeaviateInvalidInputError)
  end

  it "test_bad_aggregate_inputs" do
    # near text
    expect_invalid { aggregate.near_text(42, object_limit: 10) }
    expect_invalid { aggregate.near_text("hi", certainty: "wrong") }
    expect_invalid { aggregate.near_text("hi", distance: "wrong") }
    expect_invalid { aggregate.near_text("hi", move_to: "wrong", object_limit: 10) }
    expect_invalid { aggregate.near_text("hi", move_away: "wrong", object_limit: 10) }
    # near object
    expect_invalid { aggregate.near_object(42, object_limit: 10) }
    # near vector
    expect_invalid { aggregate.near_vector(42, object_limit: 10) }
    # near image
    expect_invalid { aggregate.near_image(42) }
  end

  [
    [{}, true],
    [{ count: true }, false],
    [{ top_occurrences_count: true }, true],
    [{ top_occurrences_value: true }, true],
    [{ count: true, top_occurrences_value: true }, true],
    [{ top_occurrences_count: true, top_occurrences_value: true }, true]
  ].each do |kwargs, top_occurences|
    it "test_text_metrics_request_top_occurrences[#{kwargs}]" do
      text = Weaviate::Classes::Aggregate::Metrics.new("text").text(**kwargs).to_grpc.text
      expect(text.top_occurences).to be(top_occurences)
    end
  end
end
