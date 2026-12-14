# frozen_string_literal: true

# DB user expiration (weaviate-python-client#2249); the Python suite covers it in integration/test_users.py only.
RSpec.describe "users (mock)" do
  include_context "mock weaviate"

  def mock_version!(version)
    httpserver.clear
    httpserver.expect_request("/v1/.well-known/ready").respond_with_json({})
    httpserver.expect_request("/v1/meta").respond_with_json({ "version" => version })
    httpserver.expect_request("/v1/nodes").respond_with_json({ "nodes" => [{ "gitHash" => "ABC", "status" => "HEALTHY" }] })
    no_auth_mock!
  end

  let(:expires_at) { Time.utc(2030, 1, 2, 3, 4, 5) }

  it "sends expiresAt on create and parses user_expires_at" do
    mock_version!("1.41.0")
    httpserver.expect_request("/v1/users/db/new-user", method: "POST",
                                                         json: { "expiresAt" => "2030-01-02T03:04:05.000000Z" })
              .respond_with_json({ "apikey" => "key" }, status: 201)
    httpserver.expect_request("/v1/users/db/new-user", method: "GET").respond_with_json(
      { "userId" => "new-user", "roles" => [], "active" => true, "dbUserType" => "db_user",
        "expiresAt" => "2030-01-02T03:04:05Z" }
    )
    httpserver.expect_request("/v1/users/own-info").respond_with_json(
      { "username" => "admin-user", "roles" => [], "expiresAt" => "0001-01-01T00:00:00Z" }
    )
    client = connect_mock_client
    expect(client.users.db.create(user_id: "new-user", user_expires_at: expires_at)).to eq("key")
    expect(client.users.db.get(user_id: "new-user").user_expires_at).to eq(expires_at)
    expect(client.users.get_my_user.user_expires_at).to be_nil
  ensure
    client&.close
  end

  it "update_user_expiration sends expiresAt or neverExpires" do
    mock_version!("1.41.0")
    httpserver.expect_request("/v1/users/db/u/expiration", method: "PUT",
                                                           json: { "expiresAt" => "2030-01-02T03:04:05.000000Z" })
              .respond_with_json({})
    client = connect_mock_client
    expect(client.users.db.update_user_expiration(user_id: "u", user_expires_at: expires_at)).to be_nil
    httpserver.clear
    httpserver.expect_request("/v1/users/db/u/expiration", method: "PUT", json: { "neverExpires" => true })
              .respond_with_json({})
    expect(client.users.db.update_user_expiration(user_id: "u", user_expires_at: nil)).to be_nil
  ensure
    client&.close
  end

  it "raises WeaviateUnsupportedFeatureError below 1.41" do
    mock_version!("1.40.2")
    client = connect_mock_client
    expect { client.users.db.create(user_id: "u", user_expires_at: expires_at) }
      .to raise_error(Weaviate::Exceptions::WeaviateUnsupportedFeatureError)
    expect { client.users.db.update_user_expiration(user_id: "u", user_expires_at: nil) }
      .to raise_error(Weaviate::Exceptions::WeaviateUnsupportedFeatureError)
  ensure
    client&.close
  end
end
