# frozen_string_literal: true

# Port of test_min_version in weaviate-python-client/mock_tests/test_collection.py.
RSpec.describe "minimum Weaviate version (mock)" do
  include_context "mock weaviate"

  [["1.31.0", false], ["1.32.0", true]].each do |version, supported|
    it "test_min_version[#{version}]" do
      httpserver.clear
      httpserver.expect_request("/v1/.well-known/ready").respond_with_json({})
      httpserver.expect_request("/v1/meta").respond_with_json({ "version" => version })
      no_auth_mock!
      if supported
        client = connect_mock_client
        expect(client.connected?).to be(true)
        client.close
      else
        expect { connect_mock_client }.to raise_error(Weaviate::Exceptions::WeaviateStartUpError, /1\.32\.0 or higher/)
      end
    end
  end
end
