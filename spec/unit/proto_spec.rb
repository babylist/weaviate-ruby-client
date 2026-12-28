# frozen_string_literal: true

RSpec.describe Weaviate::V1::BatchDeleteReply do
  it "test_batch_delete_reply_has_optional_limit" do
    expect(described_class.new).not_to be_has_limit
    expect(described_class.new(limit: 0)).to be_has_limit
  end
end

RSpec.describe Weaviate::Outputs::Data::DeleteManyReturn do
  it "defaults limit to nil for existing callers" do
    expect(described_class.new(failed: 0, matches: 0, objects: nil, successful: 0).limit).to be_nil
  end
end
